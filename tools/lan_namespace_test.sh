#!/bin/sh
# Two network namespaces joined by a veth pair. The host only advertises on
# that link. A joiner that required 255.255.255.255 from a wildcard socket
# would see an empty list here.
set -eu
GODOT="${1:-godot}"
ROOT="$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)"
sudo ip netns del sh1 2>/dev/null || true
sudo ip netns del sh2 2>/dev/null || true
sudo ip link del veth-sh1 2>/dev/null || true
sudo ip netns add sh1
sudo ip netns add sh2
sudo ip link add veth-sh1 type veth peer name veth-sh2
sudo ip link set veth-sh1 netns sh1
sudo ip link set veth-sh2 netns sh2
sudo ip netns exec sh1 ip link set lo up
sudo ip netns exec sh2 ip link set lo up
sudo ip netns exec sh1 ip addr add 10.88.1.1/24 dev veth-sh1
sudo ip netns exec sh2 ip addr add 10.88.1.2/24 dev veth-sh2
sudo ip netns exec sh1 ip link set veth-sh1 up
sudo ip netns exec sh2 ip link set veth-sh2 up
sudo ip netns exec sh1 ip link set veth-sh1 mtu 1500
sudo ip netns exec sh2 ip link set veth-sh2 mtu 1500
rm -f /tmp/shardhold-ns-host.txt /tmp/shardhold-ns-join.txt
sudo ip netns exec sh1 "$GODOT" --headless --path "$ROOT" -- --lan-beacon host /tmp/shardhold-ns-host.txt "Namespace Host" &
HPID=$!
sleep 0.6
sudo ip netns exec sh2 "$GODOT" --headless --path "$ROOT" -- --lan-beacon join /tmp/shardhold-ns-join.txt "Namespace Join" &
JPID=$!
wait "$HPID" || true
wait "$JPID" || true
echo "----- host -----"
cat /tmp/shardhold-ns-host.txt
echo "----- join -----"
cat /tmp/shardhold-ns-join.txt
sudo ip netns del sh1 || true
sudo ip netns del sh2 || true
grep -q "ok=1" /tmp/shardhold-ns-host.txt
grep -q "ok=1" /tmp/shardhold-ns-join.txt
grep -q "Namespace Host" /tmp/shardhold-ns-join.txt
echo "NAMESPACE DISCOVER PASS"
