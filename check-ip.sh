#!/usr/bin/env bash
virsh domifaddr $1 || {
  MAC=$(virsh domiflist home-lab | awk '/virtio/ {print $5}')
  grep -i "$MAC" /var/lib/libvirt/dnsmasq/*.leases
}

