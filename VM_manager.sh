#!/usr/bin/env bash
set -euo pipefail

# ========= CONFIG =========
VM_BASE_DIR="/home/l/vm"
IMAGES_DIR="$VM_BASE_DIR/images"
VMS_DIR="$VM_BASE_DIR/vms"
CLOUD_INIT_DIR="$VM_BASE_DIR/cloud-init"
UBUNTU_IMAGE="jammy-server-cloudimg-amd64.img"
UBUNTU_IMAGE_QCOW2="ubuntu-22.04.qcow2"

# ========= HELP =========
usage() {
  cat <<EOF
Usage: $0 {create|destroy|list} VM_NAME

Commands:
  create VM_NAME   Create a new VM with given name
  destroy VM_NAME  Destroy and remove a VM with given name
  list             List all VMs
EOF
}

# ========= HELPERS =========
check_ubuntu_image() {
  local qcow2_path="$IMAGES_DIR/$UBUNTU_IMAGE_QCOW2"

  if [[ ! -f "$qcow2_path" ]]; then
    echo ">>> Ubuntu base image missing. Downloading..."
    mkdir -p "$IMAGES_DIR"
    
    # Download the proper cloud image (already in qcow2 format)
    if ! wget -O "$qcow2_path" "https://cloud-images.ubuntu.com/releases/22.04/release/ubuntu-22.04-server-cloudimg-amd64.img"; then
      echo "Failed to download image"
      exit 1
    fi
    
    # Verify the image
    if ! qemu-img check "$qcow2_path"; then
      echo "Image verification failed"
      exit 1
    fi
  fi

  echo ">>> Ubuntu base image ready at $qcow2_path"
}




generate_seed_iso() {
  local vm="$1"
  local seed_dir="$CLOUD_INIT_DIR/$vm"
  local seed_iso="$seed_dir/seed.iso"
  mkdir -p "$seed_dir"
  if [[ ! -f "$seed_iso" ]]; then
    echo ">>> Generating cloud-init seed.iso for $vm"
    if [[ ! -f "$seed_dir/user-data" || ! -f "$seed_dir/meta-data" ]]; then
      echo ">>> Missing user-data or meta-data in $seed_dir"
      exit 1
    fi
    cloud-localds "$seed_iso" "$seed_dir/user-data" "$seed_dir/meta-data"
  fi
  [[ -f "$seed_iso" ]] || { echo "Failed to generate seed.iso"; exit 1; }
}

# ========= ACTIONS =========
create_vm() {
  local vm="$1"
  local base="$IMAGES_DIR/$UBUNTU_IMAGE_QCOW2"
  local disk="$VMS_DIR/$vm.qcow2"
  local seed="$CLOUD_INIT_DIR/$vm/seed.iso"

  check_ubuntu_image
  generate_seed_iso "$vm"
  mkdir -p "$VMS_DIR"

  echo ">>> Creating disk for $vm"
  # Copy instead of using backing file
  cp "$base" "$disk"
  qemu-img resize "$disk" 20G

  echo ">>> Installing VM $vm"
  virt-install \
    --name "$vm" --ram 2048 --vcpus 2 \
    --disk path="$disk",format=qcow2,bus=virtio,cache=writeback \
    --disk path="$seed",device=cdrom,readonly=on \
    --os-variant ubuntu22.04 \
    --network network=default,model=virtio \
    --boot hd \
    --graphics spice \
    --noautoconsole \
    --import
}
# create_vm() {
#   local vm="$1"
#   local base="$IMAGES_DIR/$UBUNTU_IMAGE_QCOW2"
#   local disk="$VMS_DIR/$vm.qcow2"
#   local seed="$CLOUD_INIT_DIR/$vm/seed.iso"
#
#   check_ubuntu_image
#   generate_seed_iso "$vm"
#   mkdir -p "$VMS_DIR"
#
#   echo ">>> Creating disk for $vm"
#   qemu-img create -f qcow2 -F qcow2 -b "$base" "$disk" 20G
#
#   echo ">>> Installing VM $vm"
#   virt-install \
#     --name "$vm" --ram 2048 --vcpus 2 \
#     --disk path="$disk",format=qcow2,bus=virtio \
#     --disk path="$seed",device=cdrom,bus=sata \
#     --os-variant ubuntu22.04 \
#     --network network=default,model=virtio \
#     --boot hd,cdrom \
#     --graphics spice \
#     --video qxl \
#     --noautoconsole \
#     --import
# }


destroy_vm() {
  local vm="$1"
  echo ">>> Destroying VM $vm"
  if virsh dominfo "$vm" &>/dev/null; then
    virsh destroy "$vm" || true
    virsh undefine "$vm" --remove-all-storage || true
  fi
  rm -f "$VMS_DIR/$vm.qcow2"
  echo ">>> VM $vm removed"
  rm -f "$CLOUD_INIT_DIR/$vm/seed.iso"
}

list_vms() {
  echo ">>> Existing VMs:"
  virsh list --all
}

# ========= MAIN =========
cmd="${1:-}"
vm="${2:-}"

case "$cmd" in
  create) [[ -n "$vm" ]] || { usage; exit 1; }; create_vm "$vm" ;;
  destroy) [[ -n "$vm" ]] || { usage; exit 1; }; destroy_vm "$vm" ;;
  list) list_vms ;;
  *) usage ;;
esac

