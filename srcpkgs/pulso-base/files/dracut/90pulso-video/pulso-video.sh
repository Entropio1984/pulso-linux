#!/bin/sh
if [ "$(getarg pulso.video=)" = seguro ]; then
	mkdir -p /run/modprobe.d
	cp /usr/share/pulso/video/sin-controladores.conf /run/modprobe.d/pulso-video.conf
fi
