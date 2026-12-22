#!/usr/bin/env python3
# A fake Sonos on 127.0.0.1, for Play On's UPnP side without a speaker in
# the house (Linux/App/UPnP.swift). It describes itself as a Sonos room,
# says its topology (two rooms playing together, a bonded surround that is
# no row), and keeps an AVTransport's state as a Sonos does: a song plays
# for its DIDL duration (at most FAKE_SECONDS, 6 by default) and then the
# song set by SetNextAVTransportURI plays, as a Sonos goes on by itself, or
# with none the transport is STOPPED. Every action is printed, so a test
# reads what the app said. FAKE_NO_NEXT=1 faults on SetNext, as a renderer
# without it does.
#
# As a Sonos it has a queue too (Q:0: AddURIToQueue,
# RemoveTrackRangeFromQueue, RemoveAllTracksFromQueue, played by
# SetAVTransportURI x-rincon-queue:…#0 and Seek TRACK_NR), going through it
# song by song, Track in GetPositionInfo saying where; at its end STOPPED and
# back at Track 1, as a Sonos is believed to (not measured).
# FAKE_NO_QUEUE=1 faults on the queue's actions. Each AddURIToQueue takes a
# tenth of a second, as over Wi-Fi; a song named "lost" goes in but its
# answer does not come back whole (a fault), one named "refused" does not go
# in. GET /queue lists the queue's songs, for the check.
#
#   dev/fake-upnp-renderer.py 1400
#   JUKEBOX_UPNP_DEVICE=http://127.0.0.1:1400/xml/device_description.xml \
#     JUKEBOX_CHECK=upnp .build-linux/debug/Jukebox
# The plain renderer: …/xml/renderer.xml instead.
import html
import os
import re
import sys
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

PORT = int(sys.argv[1]) if len(sys.argv) > 1 else 1400
BASE = f"http://127.0.0.1:{PORT}"
LIMIT = float(os.environ.get("FAKE_SECONDS", "6"))

DESCRIPTION = f"""<?xml version="1.0" encoding="utf-8" ?>
<root xmlns="urn:schemas-upnp-org:device-1-0"><device>
<deviceType>urn:schemas-upnp-org:device:ZonePlayer:1</deviceType>
<friendlyName>127.0.0.1 - Sonos One - RINCON_FAKE01400</friendlyName>
<manufacturer>Sonos, Inc.</manufacturer><modelName>Sonos One</modelName>
<UDN>uuid:RINCON_FAKE01400</UDN><roomName>Fake Room</roomName>
<serviceList><service><serviceType>urn:schemas-upnp-org:service:ZoneGroupTopology:1</serviceType>
<controlURL>/ZoneGroupTopology/Control</controlURL></service></serviceList>
<deviceList><device><deviceType>urn:schemas-upnp-org:device:MediaRenderer:1</deviceType>
<UDN>uuid:RINCON_FAKE01400_MR</UDN><serviceList>
<service><serviceType>urn:schemas-upnp-org:service:RenderingControl:1</serviceType>
<controlURL>/MediaRenderer/RenderingControl/Control</controlURL></service>
<service><serviceType>urn:schemas-upnp-org:service:AVTransport:1</serviceType>
<controlURL>/MediaRenderer/AVTransport/Control</controlURL></service>
</serviceList></device></deviceList></device></root>"""

# The same transport as a plain DLNA renderer, for SSDP_ANSWER.
RENDERER = f"""<?xml version="1.0"?>
<root xmlns="urn:schemas-upnp-org:device-1-0"><device>
<deviceType>urn:schemas-upnp-org:device:MediaRenderer:1</deviceType>
<friendlyName>Fake Speaker</friendlyName><manufacturer>Jukebox</manufacturer><modelName>Fake Renderer</modelName>
<UDN>uuid:fake-renderer-1</UDN><serviceList>
<service><serviceType>urn:schemas-upnp-org:service:RenderingControl:1</serviceType>
<controlURL>/MediaRenderer/RenderingControl/Control</controlURL></service>
<service><serviceType>urn:schemas-upnp-org:service:AVTransport:1</serviceType>
<controlURL>/MediaRenderer/AVTransport/Control</controlURL></service>
</serviceList></device></root>"""

TOPOLOGY = f"""<ZoneGroupState><ZoneGroups><ZoneGroup Coordinator="RINCON_FAKE01400" ID="RINCON_FAKE01400:1">
<ZoneGroupMember UUID="RINCON_FAKE01400" Location="{BASE}/xml/device_description.xml" ZoneName="Fake Room">
<Satellite UUID="RINCON_SUB01400" Location="{BASE}/xml/device_description.xml" ZoneName="Fake Room" Invisible="1"/>
</ZoneGroupMember>
<ZoneGroupMember UUID="RINCON_KITCHEN01400" Location="{BASE}/xml/device_description.xml" ZoneName="Fake Kitchen"/>
<ZoneGroupMember UUID="RINCON_SURROUND01400" Location="{BASE}/xml/device_description.xml" ZoneName="Fake Room" Invisible="1"/>
</ZoneGroup></ZoneGroups><VanishedDevices></VanishedDevices></ZoneGroupState>"""

state = {"transport": "NO_MEDIA_PRESENT", "uri": "", "length": LIMIT, "at": 0.0, "since": None, "volume": 20,
         "next": None, "queue": [], "track": 0, "from_queue": False}
QUEUE_ACTIONS = {"AddURIToQueue", "RemoveTrackRangeFromQueue", "RemoveAllTracksFromQueue",
                 "SetPlayMode"}


def to_track(number):
    """Track `number` (1 for the first) of the queue becomes the one playing."""
    uri, length = state["queue"][number - 1]
    state.update(track=number, uri=uri, length=length)


def enqueue(songs, first):
    """Into the queue at `first` (1 for the first), or at its end for 0."""
    at = len(state["queue"]) if first == 0 else first - 1
    state["queue"][at:at] = songs
    if state["from_queue"] and state["track"] > at:
        state["track"] += len(songs)
    print(f"fake: queue {[u.rsplit('/', 1)[-1] for u, _ in state['queue']]}", flush=True)


def names():
    return [u.rsplit("/", 1)[-1].split("?")[0] for u, _ in state["queue"]]


def seconds_of(metadata):
    length = re.search(r'duration="([0-9:.]+)"', metadata)
    if not length:
        return LIMIT
    h, m, s = length.group(1).split(":")
    return min(LIMIT, int(h) * 3600 + int(m) * 60 + float(s))


def position():
    at = state["at"]
    if state["since"] is not None:
        at += time.time() - state["since"]
    if at >= state["length"] and state["transport"] == "PLAYING" and state["from_queue"]:
        while at >= state["length"] and state["track"] < len(state["queue"]):
            at -= state["length"]
            to_track(state["track"] + 1)
            state.update(at=at, since=time.time())
            print(f"fake: on to track {state['track']} {state['uri']}", flush=True)
        if at >= state["length"]:
            # The queue's end: stopped, back at its first song.
            to_track(1)
            state.update(transport="STOPPED", at=0.0, since=None)
            print("fake: queue ended", flush=True)
            return 0.0
        return at
    if at >= state["length"] and state["transport"] == "PLAYING" and state["next"]:
        # On to the next by itself, what was over carried into it.
        uri, length = state["next"]
        at -= state["length"]
        state.update(uri=uri, length=length, at=at, since=time.time(), next=None)
        print(f"fake: on to next {uri}", flush=True)
    if at >= state["length"] and state["transport"] == "PLAYING":
        # The song is over: stopped, at the start, as a Sonos is.
        state.update(transport="STOPPED", at=0.0, since=None)
        print("fake: ended", flush=True)
        return 0.0
    return at


def hms(seconds):
    whole = int(seconds)
    return f"{whole // 3600}:{whole // 60 % 60:02d}:{whole % 60:02d}"


def argument(body, name):
    found = re.search(rf"<{name}>(.*?)</{name}>", body, re.S)
    return html.unescape(found.group(1)) if found else ""


class Handler(BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def send(self, code, text):
        data = text.encode()
        self.send_response(code)
        self.send_header("Content-Type", 'text/xml; charset="utf-8"')
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def fault(self):
        self.send(500, "<s:Envelope xmlns:s=\"http://schemas.xmlsoap.org/soap/envelope/\"><s:Body><s:Fault>"
                       "<faultstring>UPnPError</faultstring><detail><UPnPError><errorCode>401</errorCode>"
                       "</UPnPError></detail></s:Fault></s:Body></s:Envelope>")

    def do_GET(self):
        if self.path == "/xml/device_description.xml":
            self.send(200, DESCRIPTION)
        elif self.path == "/xml/renderer.xml":
            self.send(200, RENDERER)
        elif self.path == "/queue":
            self.send(200, " ".join(names()))
        else:
            self.send(404, "")

    def do_POST(self):
        body = self.rfile.read(int(self.headers.get("Content-Length", 0))).decode()
        soap = self.headers.get("SOAPACTION", "").strip('"')
        service, _, action = soap.partition("#")
        values = {}
        position()
        if action in QUEUE_ACTIONS and os.environ.get("FAKE_NO_QUEUE"):
            action = "Unknown"
        if action == "GetZoneGroupState":
            values["ZoneGroupState"] = TOPOLOGY
        elif action == "AddURIToQueue":
            uri = argument(body, "EnqueuedURI")
            time.sleep(0.1)
            if "/refused" not in uri:
                enqueue([(uri, seconds_of(argument(body, "EnqueuedURIMetaData")))],
                        int(argument(body, "DesiredFirstTrackNumberEnqueued") or 0))
            if "/refused" in uri or "/lost" in uri:
                self.fault()
                return
        elif action == "RemoveTrackRangeFromQueue":
            start, count = int(argument(body, "StartingIndex")), int(argument(body, "NumberOfTracks"))
            del state["queue"][start - 1:start - 1 + count]
            print(f"fake: queue {[u.rsplit('/', 1)[-1] for u, _ in state['queue']]}", flush=True)
        elif action == "RemoveAllTracksFromQueue":
            state["queue"] = []
        elif action == "SetPlayMode":
            pass
        elif action == "SetAVTransportURI" and argument(body, "CurrentURI").startswith("x-rincon-queue:"):
            state.update(from_queue=True, transport="STOPPED", at=0.0, since=None, next=None)
            if state["queue"]:
                to_track(1)
            print(f"fake: SetAVTransportURI {argument(body, 'CurrentURI')}", flush=True)
        elif action == "Seek" and argument(body, "Unit") == "TRACK_NR":
            to_track(int(argument(body, "Target")))
            state.update(at=0.0, since=time.time() if state["transport"] == "PLAYING" else None)
        elif action == "SetAVTransportURI":
            state["uri"] = argument(body, "CurrentURI")
            metadata = argument(body, "CurrentURIMetaData")
            state.update(transport="STOPPED", length=seconds_of(metadata), at=0.0, since=None, next=None,
                         from_queue=False)
            title = re.search(r"<dc:title>(.*?)</dc:title>", metadata)
            print(f"fake: SetAVTransportURI {state['uri']} title={html.unescape(title.group(1)) if title else None}", flush=True)
        elif action == "SetNextAVTransportURI" and not os.environ.get("FAKE_NO_NEXT"):
            uri = argument(body, "NextURI")
            state["next"] = (uri, seconds_of(argument(body, "NextURIMetaData"))) if uri else None
            print(f"fake: SetNextAVTransportURI {uri or '(none)'}", flush=True)
        elif action == "Play":
            state.update(transport="PLAYING", since=time.time())
        elif action == "Pause":
            state.update(transport="PAUSED_PLAYBACK", at=position(), since=None)
        elif action == "Stop":
            state.update(transport="STOPPED", at=0.0, since=None)
        elif action == "Seek":
            target = argument(body, "Target")
            h, m, s = target.split(":")
            playing = state["transport"] == "PLAYING"
            state.update(at=int(h) * 3600 + int(m) * 60 + float(s), since=time.time() if playing else None)
        elif action == "GetTransportInfo":
            values = {"CurrentTransportState": state["transport"], "CurrentTransportStatus": "OK", "CurrentSpeed": "1"}
        elif action == "GetPositionInfo":
            values = {"Track": str(state["track"] if state["from_queue"] else 1), "TrackDuration": hms(state["length"]), "TrackURI": state["uri"],
                      "RelTime": hms(position()), "AbsTime": "NOT_IMPLEMENTED"}
        elif action == "GetVolume":
            values = {"CurrentVolume": str(state["volume"])}
        elif action == "SetVolume":
            state["volume"] = int(argument(body, "DesiredVolume"))
        else:
            self.fault()
            return
        if not action.startswith("Get"):
            print(f"fake: {action} -> {state['transport']} at {position():.1f} volume {state['volume']}", flush=True)
        inner = "".join(f"<{k}>{html.escape(v, quote=False)}</{k}>" for k, v in values.items())
        self.send(200, '<s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/"><s:Body>'
                       f'<u:{action}Response xmlns:u="{service}">{inner}</u:{action}Response></s:Body></s:Envelope>')


def answer_searches():
    """SSDP_ANSWER=1: answers every MediaRenderer M-SEARCH on this machine's
    own multicast loop with the plain renderer, so the app's SSDP is heard
    (from the machine itself, which a host firewall lets through). The print
    is the proof: the app lists no speaker found on this computer."""
    import socket
    import struct
    listen = socket.socket(socket.AF_INET, socket.SOCK_DGRAM, socket.IPPROTO_UDP)
    listen.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    listen.bind(("", 1900))
    listen.setsockopt(socket.IPPROTO_IP, socket.IP_ADD_MEMBERSHIP,
                      struct.pack("4s4s", socket.inet_aton("239.255.255.250"), socket.inet_aton("0.0.0.0")))
    while True:
        data, sender = listen.recvfrom(4096)
        text = data.decode(errors="replace")
        if text.startswith("M-SEARCH") and "MediaRenderer" in text:
            print(f"fake: M-SEARCH from {sender[0]}:{sender[1]}", flush=True)
            listen.sendto((f"HTTP/1.1 200 OK\r\nCACHE-CONTROL: max-age=1800\r\nEXT:\r\nLOCATION: {BASE}/xml/renderer.xml\r\n"
                           "ST: urn:schemas-upnp-org:device:MediaRenderer:1\r\nUSN: uuid:fake-renderer-1::"
                           "urn:schemas-upnp-org:device:MediaRenderer:1\r\n\r\n").encode(), sender)


if os.environ.get("SSDP_ANSWER"):
    import threading
    threading.Thread(target=answer_searches, daemon=True).start()
ThreadingHTTPServer(("127.0.0.1", PORT), Handler).serve_forever()
