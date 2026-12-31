#!/bin/bash
# find IP Webcam on the local subnet (port 8080 /shot.jpg)
# usage (on the Pi): SUBNET=<first three octets, e.g. 192.0.2> bash find_phone.sh
SUBNET=${SUBNET:?set SUBNET to the first three octets of the LAN, e.g. 192.0.2}
for h in $(seq 2 254); do (c=$(curl -s -m 2 -o /dev/null -w "%{http_code}" http://$SUBNET.$h:8080/shot.jpg); [ "$c" = 200 ] && echo "PHONE $SUBNET.$h") & done; wait
