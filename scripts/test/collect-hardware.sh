#!/bin/sh
# collect-hardware.sh - read-only hardware / firmware / OS inventory
#
# Target: Loongson LoongArch servers (also runs on x86_64 for dry-run).
# Design goals:
#   * POSIX sh, no bashisms, runs on unknown LoongArch distributions.
#   * Read-only: only writes into the chosen output directory.
#   * Tolerant: missing commands, permission errors and unsupported
#     /proc or /sys files are recorded as evidence, never fatal.
#   * Repeatable: same command set, timestamped output directory.
#
# Usage:
#   sh scripts/test/collect-hardware.sh [--output DIR] [--smart]
#
# Options:
#   -o, --output DIR   output directory (default: ./hardware-report-<host>-<UTC>)
#       --smart        also run smartctl -a on each whole disk (may take time,
#                      may wake sleeping disks; still read-only)
#   -h, --help         show help
#
# Output:
#   <DIR>/hardware-report.md   auto-filled form + evidence pointers
#   <DIR>/summary.txt          key=value summary
#   <DIR>/raw/*.txt            raw command / sysfs snapshots
#
# Exit: 0 report written; 2 usage error; 3 cannot create output directory.
#
# STATUS: dry-run only on x86_64 host; NOT verified on real LoongArch hardware.
# Version: 2026-12-27.1 (adds read-only openEuler/RPM and KVM host readiness)

set -u
LC_ALL=C
export LC_ALL
PATH="$PATH:/usr/local/sbin:/usr/sbin:/sbin"
umask 077

SCRIPT_VERSION="2026-12-27.1"

usage() {
    cat <<'EOF'
collect-hardware.sh - read-only hardware/firmware/OS inventory (POSIX sh)

Usage:
  sh collect-hardware.sh [--output DIR] [--smart]

Options:
  -o, --output DIR   output directory (default: ./hardware-report-<host>-<UTC>)
      --smart        also run 'smartctl -a' on each whole disk (read-only, slower)
  -h, --help         show this help

The script only writes inside the output directory. It never installs packages,
changes network settings, edits /etc, starts services or reboots the machine.
It also records openEuler/RPM package and KVM/QEMU/libvirt host-readiness
information when available (read-only; no dnf/yum command is executed).
EOF
}

OUT=""
SMART=0
while [ $# -gt 0 ]; do
    case "$1" in
        -o|--output)
            if [ $# -lt 2 ]; then echo "error: $1 needs a directory" >&2; exit 2; fi
            OUT=$2; shift 2 ;;
        --output=*) OUT=${1#--output=}; shift ;;
        --smart) SMART=1; shift ;;
        -h|--help) usage; exit 0 ;;
        *) echo "error: unknown argument: $1" >&2; usage >&2; exit 2 ;;
    esac
done

HOST=$(hostname 2>/dev/null || uname -n 2>/dev/null || echo unknown)
SAFE_HOST=$(printf '%s' "$HOST" | tr -c 'A-Za-z0-9._-' '_')
TS=$(date -u +%Y%m%dT%H%M%SZ 2>/dev/null || date +%Y%m%dT%H%M%S 2>/dev/null || echo unknown)
if [ -z "$OUT" ]; then
    OUT="./hardware-report-${SAFE_HOST}-${TS}"
fi
if [ -e "$OUT" ]; then
    OUT="${OUT}-$$"
fi
if ! mkdir -p "$OUT/raw" 2>/dev/null; then
    echo "error: cannot create output directory: $OUT" >&2
    exit 3
fi
OUT=$(CDPATH= cd -- "$OUT" && pwd) || exit 3
REPORT="$OUT/hardware-report.md"
SUMMARY="$OUT/summary.txt"
RAW="$OUT/raw"

have() { command -v "$1" >/dev/null 2>&1; }

SUDO=""
UID_NOW=$(id -u 2>/dev/null || echo 1)
if [ "$UID_NOW" -ne 0 ] 2>/dev/null; then
    if have sudo && sudo -n true >/dev/null 2>&1; then
        SUDO="sudo -n"
    fi
fi

# run NAME CMD [ARGS...] -> raw/NAME.txt
run() {
    name=$1; shift
    {
        printf '# CMD:'
        for a in "$@"; do printf ' %s' "$a"; done
        printf '\n'
        if have "$1"; then
            if have timeout; then
                timeout 20 "$@" 2>&1
            else
                "$@" 2>&1
            fi
            printf '\n# EXIT: %s\n' "$?"
        else
            printf '# SKIPPED: command not found: %s\n# EXIT: 127\n' "$1"
        fi
    } > "$RAW/$name.txt" 2>&1
}

# run_sh NAME "SHELL COMMAND" -> raw/NAME.txt
run_sh() {
    name=$1; cmd=$2
    {
        printf '# CMD(sh): %s\n' "$cmd"
        if have timeout; then
            timeout 20 sh -c "$cmd" 2>&1
        else
            sh -c "$cmd" 2>&1
        fi
        printf '\n# EXIT: %s\n' "$?"
    } > "$RAW/$name.txt" 2>&1
}

# run_root: try sudo -n when available, otherwise run unprivileged and record
# the permission error (which is itself useful evidence).
run_root() {
    name=$1; shift
    if [ "$UID_NOW" -eq 0 ] 2>/dev/null; then
        run "$name" "$@"
    elif [ -n "$SUDO" ]; then
        run "$name" $SUDO "$@"
    else
        run "$name" "$@"
    fi
}

# snap NAME PATH -> raw/NAME.txt
snap() {
    name=$1; src=$2
    if [ -r "$src" ]; then
        cat "$src" > "$RAW/$name.txt" 2>&1 || printf '# READ ERROR: %s\n' "$src" > "$RAW/$name.txt"
    else
        printf '# MISSING or unreadable: %s\n' "$src" > "$RAW/$name.txt"
    fi
}

# listdir NAME DIR
listdir() {
    name=$1; dir=$2
    if [ -e "$dir" ]; then
        ls -la "$dir" > "$RAW/$name.txt" 2>&1
    else
        printf '# MISSING: %s\n' "$dir" > "$RAW/$name.txt"
    fi
}

# glob_snap NAME GLOB... -> concatenate all matching files
glob_snap() {
    name=$1; shift
    out="$RAW/$name.txt"
    : > "$out"
    found=0
    for f in "$@"; do
        [ -e "$f" ] || continue
        found=1
        printf '### %s\n' "$f" >> "$out"
        cat "$f" >> "$out" 2>&1
        printf '\n' >> "$out"
    done
    if [ "$found" -eq 0 ]; then
        printf '# NO MATCH: %s\n' "$*" >> "$out"
    fi
}

# dump key=value sysfs globs
dump_sysfs() {
    name=$1; shift
    out="$RAW/$name.txt"
    {
        for f in "$@"; do
            [ -r "$f" ] || continue
            printf '%s=' "$f"
            cat "$f" 2>/dev/null | tr '\n' ' '
            printf '\n'
        done
    } > "$out" 2>&1
}

# ---------------------------------------------------------------- collection
printf 'collecting...\n' >&2

# --- system / OS / boot
run uname uname -a
run hostname hostname
run id id
run uptime uptime
run date date -u
run os-release-cmd sh -c 'cat /etc/os-release 2>/dev/null || cat /usr/lib/os-release 2>/dev/null'
snap os-release /etc/os-release
snap openeuler-release /etc/openEuler-release
glob_snap openeuler-release-files /etc/openEuler-release /etc/openEuler-release.*
snap debian-version /etc/debian_version
run lsb_release lsb_release -a
run rpm-version rpm --version
run rpm-qa rpm -qa
run rpm-q-openeuler-release rpm -q openEuler-release
run dpkg-arch dpkg --print-architecture
run dpkg-foreign dpkg --print-foreign-architectures
run dpkg-version dpkg --version
run dpkg-packages dpkg-query -W -f='${Package}\t${Version}\t${Architecture}\n'
run apt-version apt --version
run apt-policy apt-cache policy
run systemd-version systemctl --version
run systemd-state systemctl is-system-running
run init-comm cat /proc/1/comm
run hostnamectl hostnamectl
run systemd-detect-virt systemd-detect-virt
run systemd-detect-virt-vm systemd-detect-virt --vm
run cmdline cat /proc/cmdline
snap kernel-config /boot/config-$(uname -r 2>/dev/null)
run modules lsmod
run mount mount
run df df -hT
run free free -h
run timedatectl timedatectl
run chronyc-tracking chronyc tracking
run chronyc-sources chronyc sources -v
run ntpq-peers ntpq -p
run sensors sensors
run lsusb lsusb

# --- openEuler / virtualization host readiness (read-only)
# Never runs dnf/yum, never starts/stops services, never reboots.
{
    printf '# rpm -q / rpm -qi for key virtualization packages (read-only)\n'
    if have rpm; then
        for p in qemu-system-loongarch64 qemu-system-loongarch qemu-img qemu \
                 libvirt libvirt-daemon libvirt-client virt-install virt-viewer \
                 libguestfs-tools edk2-loongarch64 edk2-ovmf ovmf edk2 \
                 kernel kernel-core kernel-modules ipmitool linux-firmware; do
            if rpm -q "$p" >/dev/null 2>&1; then
                printf '### %s\n' "$p"
                rpm -qi "$p" 2>&1
                printf '\n'
            else
                printf '### %s\n# NOT INSTALLED\n' "$p"
            fi
        done
    else
        printf '# SKIPPED: rpm not found\n'
    fi
} > "$RAW/rpm-key-packages.txt" 2>&1
{
    printf '# /dev/kvm\n'
    if [ -e /dev/kvm ]; then
        ls -l /dev/kvm 2>&1
        if [ -r /dev/kvm ]; then printf 'readable_by_current_user=yes\n'; else printf 'readable_by_current_user=no\n'; fi
        if [ -w /dev/kvm ]; then printf 'writable_by_current_user=yes\n'; else printf 'writable_by_current_user=no\n'; fi
    else
        printf '# MISSING: /dev/kvm\n'
    fi
} > "$RAW/dev-kvm.txt" 2>&1
run_sh cpu-virt-flags "grep -Ei 'kvm|virt|vmx|svm|hypervisor' /proc/cpuinfo 2>/dev/null | sort -u | head -n 40 || true"
run_sh cpu-isa-flags "grep -Ei '^(flags|Features|ISA)[[:space:]]*:|lsx|lasx' /proc/cpuinfo 2>/dev/null | sort -u | head -n 80 || true"
run_sh lsmod-kvm "lsmod 2>/dev/null | grep -Ei 'kvm|vfio' || true"
run virt-host-validate-qemu virt-host-validate qemu
run qemu-system-loongarch64-version qemu-system-loongarch64 --version
run qemu-system-loongarch-version qemu-system-loongarch --version
run qemu-img-version qemu-img --version
run_sh qemu-loongarch64-accel-help "qemu-system-loongarch64 -accel help 2>&1 || qemu-system-loongarch -accel help 2>&1 || true"
run virsh-version virsh --version
run virt-install-version virt-install --version
{
    printf '# libvirt service/process state (read-only; no service is started)\n'
    if have systemctl; then
        for svc in libvirtd virtqemud libvirt.socket virtqemud.socket; do
            printf '%s=%s\n' "$svc" "$(systemctl is-active "$svc" 2>&1)"
        done
    else
        printf '# SKIPPED: systemctl not found\n'
    fi
    if have pgrep; then
        if pgrep -x libvirtd >/dev/null 2>&1; then printf 'libvirtd_process=yes\n'; else printf 'libvirtd_process=no\n'; fi
        if pgrep -x virtqemud >/dev/null 2>&1; then printf 'virtqemud_process=yes\n'; else printf 'virtqemud_process=no\n'; fi
        if pgrep -x virtproxyd >/dev/null 2>&1; then printf 'virtproxyd_process=yes\n'; else printf 'virtproxyd_process=no\n'; fi
    else
        printf '# SKIPPED: pgrep not found\n'
    fi
} > "$RAW/libvirt-state.txt" 2>&1
LIBVIRT_RUNNING=0
if have pgrep; then
    if pgrep -x libvirtd >/dev/null 2>&1 || pgrep -x virtqemud >/dev/null 2>&1 || pgrep -x virtproxyd >/dev/null 2>&1; then
        LIBVIRT_RUNNING=1
    fi
fi
if [ "$LIBVIRT_RUNNING" -eq 1 ]; then
    if have virsh; then
        run virsh-capabilities virsh -c qemu:///system capabilities
        run virsh-nodeinfo virsh -c qemu:///system nodeinfo
    else
        printf '# SKIPPED: virsh not found\n' > "$RAW/virsh-capabilities.txt"
        printf '# SKIPPED: virsh not found\n' > "$RAW/virsh-nodeinfo.txt"
    fi
else
    printf '# SKIPPED: libvirtd/virtqemud/virtproxyd process not running; not started by script\n' > "$RAW/virsh-capabilities.txt"
    printf '# SKIPPED: libvirtd/virtqemud/virtproxyd process not running; not started by script\n' > "$RAW/virsh-nodeinfo.txt"
fi
run df-root df -hT /
run df-root-kb df -Pk /
run df-libvirt df -hT /var/lib/libvirt /var/lib/libvirt/images
run df-tmp df -hT /tmp
run_sh firmware-files "find /usr/share/edk2 /usr/share/edk2-loongarch64 /usr/share/OVMF /usr/share/qemu -maxdepth 5 -type f \\( -path '*loongarch*' -o -iname '*loongarch*' \\) 2>/dev/null | head -n 100 || true"

# --- CPU
run lscpu lscpu
run lscpu-extended lscpu -e=CPU,CORE,SOCKET,NODE,ONLINE,MAXMHZ,MINMHZ,MHZ
run numactl numactl -H
snap proc-cpuinfo /proc/cpuinfo
snap cpu-online /sys/devices/system/cpu/online
snap cpu-possible /sys/devices/system/cpu/possible
snap cpu-present /sys/devices/system/cpu/present
run_root dmidecode-processor dmidecode -t processor
run_root dmidecode-cache dmidecode -t cache
dump_sysfs cpufreq \
    /sys/devices/system/cpu/cpu0/cpufreq/scaling_cur_freq \
    /sys/devices/system/cpu/cpu0/cpufreq/cpuinfo_cur_freq \
    /sys/devices/system/cpu/cpu0/cpufreq/scaling_max_freq \
    /sys/devices/system/cpu/cpu0/cpufreq/cpuinfo_max_freq \
    /sys/devices/system/cpu/cpu0/cpufreq/scaling_min_freq \
    /sys/devices/system/cpu/cpu0/cpufreq/scaling_governor \
    /sys/devices/system/cpu/cpu0/cpufreq/scaling_driver

# --- memory / ECC
snap proc-meminfo /proc/meminfo
run_root dmidecode-memory dmidecode -t memory
run_root dmidecode-full dmidecode
run lshw-memory lshw -class memory
{
    printf '# EDAC sysfs files\n'
    if [ -d /sys/devices/system/edac ]; then
        find /sys/devices/system/edac -maxdepth 4 -type f 2>/dev/null | sort
        printf '\n# EDAC values\n'
        for f in /sys/devices/system/edac/mc/mc*/mc_name \
                 /sys/devices/system/edac/mc/mc*/ce_count \
                 /sys/devices/system/edac/mc/mc*/ue_count \
                 /sys/devices/system/edac/mc/mc*/csrow*/ce_count \
                 /sys/devices/system/edac/mc/mc*/csrow*/ue_count \
                 /sys/devices/system/edac/mc/mc*/dimm*/dimm_label \
                 /sys/devices/system/edac/mc/mc*/dimm*/dimm_location \
                 /sys/devices/system/edac/mc/mc*/dimm*/dimm_mem_type \
                 /sys/devices/system/edac/mc/mc*/dimm*/size; do
            [ -r "$f" ] || continue
            printf '%s=' "$f"
            cat "$f" 2>/dev/null
            printf '\n'
        done
    else
        printf '# MISSING: /sys/devices/system/edac\n'
    fi
} > "$RAW/edac.txt" 2>&1
run ras-mc-ctl ras-mc-ctl --status

# --- mainboard / firmware / UEFI
{
    printf '# /sys/class/dmi/id\n'
    for f in /sys/class/dmi/id/*; do
        [ -f "$f" ] || continue
        [ -r "$f" ] || continue
        printf '%s=' "${f##*/}"
        cat "$f" 2>/dev/null | tr '\n' ' '
        printf '\n'
    done
} > "$RAW/dmi-id.txt" 2>&1
run_root dmidecode-system dmidecode -t system
run_root dmidecode-baseboard dmidecode -t baseboard
run_root dmidecode-bios dmidecode -t bios
run_root dmidecode-chassis dmidecode -t chassis
run_root dmidecode-slots dmidecode -t slot
run_root dmidecode-ipmi dmidecode -t 38
run efibootmgr-v efibootmgr -v
run bootctl-status bootctl status
run mokutil-sb mokutil --sb-state
run fwupdmgr-devices fwupdmgr get-devices --no-unreported-check --no-metadata-check
run fwupdmgr-version fwupdmgr --version
{
    printf '# /sys/firmware/efi\n'
    if [ -d /sys/firmware/efi ]; then
        ls -ld /sys/firmware/efi /sys/firmware/efi/efivars 2>&1
        for f in /sys/firmware/efi/fw_platform_size \
                 /sys/firmware/efi/secure_boot \
                 /sys/firmware/efi/efi_system_partition \
                 /sys/firmware/efi/efi_secure_boot \
                 /sys/firmware/efi/runtime; do
            [ -e "$f" ] || continue
            printf '%s=' "$f"
            cat "$f" 2>/dev/null | tr '\n' ' '
            printf '\n'
        done
        printf '\n# efivars names (first 100)\n'
        ls /sys/firmware/efi/efivars 2>/dev/null | head -n 100
    else
        printf '# MISSING: /sys/firmware/efi (legacy boot or firmware without EFI runtime)\n'
    fi
    printf '\n# /sys/firmware/acpi/tables\n'
    ls -la /sys/firmware/acpi/tables 2>&1
    printf '\n# /sys/firmware/devicetree/base\n'
    if [ -d /sys/firmware/devicetree/base ]; then
        ls -la /sys/firmware/devicetree/base 2>&1
        for f in /sys/firmware/devicetree/base/model \
                 /sys/firmware/devicetree/base/compatible; do
            [ -r "$f" ] || continue
            printf '%s=' "$f"
            tr '\0' ' ' < "$f" 2>/dev/null
            printf '\n'
        done
    else
        printf '# MISSING: /sys/firmware/devicetree/base\n'
    fi
} > "$RAW/firmware-sysfs.txt" 2>&1
snap tpm-devices /sys/class/tpm/tpm0/tpm_version_major
listdir dev-tpm /dev

# --- storage / RAID / NVMe
run lsblk lsblk -a -o NAME,KNAME,PATH,TYPE,SIZE,ROTA,MODEL,SERIAL,TRAN,STATE,FSTYPE,UUID,MOUNTPOINT
run lsblk-plain lsblk -a
run blockdev-report blockdev --report
run blkid blkid
run_root fdisk-l fdisk -l
run_root sfdisk-l sfdisk -l
run_root parted-l parted -l
snap proc-partitions /proc/partitions
snap proc-mdstat /proc/mdstat
run_root mdadm-detail-scan mdadm --detail --scan
run_root mdadm-examine-scan mdadm --examine --scan
run_root dmsetup-tree dmsetup ls --tree
run_root dmsetup-info dmsetup info -c
run_root multipath-ll multipath -ll
run nvme-list nvme list
run nvme-list-subsys nvme list-subsys
run nvme-version nvme version
run smartctl-scan smartctl --scan
run smartctl-version smartctl --version
listdir sys-block /sys/block
listdir sys-nvme /sys/class/nvme
listdir sys-scsi-host /sys/class/scsi_host
run_sh lspci-storage "lspci -nnk 2>/dev/null | grep -iE -A3 'storage|raid|sata|nvme|sas|non-volatile' || true"
run_sh lspci-storage-controller "lspci -nnk 2>/dev/null | grep -iE -A3 'raid bus|sata controller|sas controller|non-volatile memory' || true"
{
    printf '# vendor RAID/HBA tools present (NOT executed)\n'
    for t in storcli storcli64 perccli perccli64 megacli MegaCli64 ssacli arcconf lsiutil sas2ircu sas3ircu; do
        if have "$t"; then
            printf '%s=%s\n' "$t" "$(command -v "$t")"
        fi
    done
} > "$RAW/raid-vendor-tools.txt" 2>&1
if [ "$SMART" -eq 1 ]; then
    if have smartctl; then
        for dev in $(lsblk -dn -o NAME 2>/dev/null | sed 's|^|/dev/|'); do
            case "$dev" in
                /dev/loop*|/dev/ram*|/dev/zram*) continue ;;
            esac
            run_root "smartctl-${dev##*/}" smartctl -a "$dev"
        done
    fi
fi

# --- network
run ip-link-brief ip -br link
run ip-link ip link
run ip-addr-brief ip -br addr
run ip-addr ip addr
run ip-route ip route
run ip-rule ip rule
run ip-stats ip -s link
run nmcli-device nmcli device status
run nmcli-connection nmcli connection show
run networkctl-status networkctl status
snap proc-net-dev /proc/net/dev
snap resolv-conf /etc/resolv.conf
snap hostname-file /etc/hostname
snap hosts-file /etc/hosts
snap nsswitch-conf /etc/nsswitch.conf
snap interfaces-file /etc/network/interfaces
glob_snap netplan-config /etc/netplan/*.yaml /etc/netplan/*.yml
glob_snap systemd-network-config /etc/systemd/network/*.network
listdir sys-class-net /sys/class/net
listdir etc-NetworkManager-connections /etc/NetworkManager/system-connections
if [ -d /sys/class/net ]; then
    for dev in /sys/class/net/*; do
        [ -e "$dev" ] || continue
        d=${dev##*/}
        [ "$d" = lo ] && continue
        run "ethtool-${d}" ethtool "$d"
        run_root "ethtool-driver-${d}" ethtool -i "$d"
    done
fi
run_sh lspci-network "lspci -nnk 2>/dev/null | grep -iE -A3 'ethernet|network controller|infiniband' || true"
run_root ethtool-permanent-addr sh -c 'for d in /sys/class/net/*; do n=${d##*/}; [ "$n" = lo ] && continue; ethtool -P "$n" 2>/dev/null; done'

# --- BMC / IPMI
run_root ipmitool-mc-info ipmitool mc info
run_root ipmitool-lan-print ipmitool lan print
run_root ipmitool-fru ipmitool fru print
run_root ipmitool-sel-info ipmitool sel info
run_root ipmitool-sdr-elist ipmitool sdr elist
run_root bmc-info bmc-info
run_root ipmi-sensors ipmi-sensors --brief
run_root ipmitool-version ipmitool -V
listdir dev-ipmi /dev

# --- GPU / accelerators / USB
run lspci lspci -nnk
run lspci-vga lspci -nnk -d ::0300
run lspci-display lspci -nnk -d ::0380
run nvidia-smi nvidia-smi -L
listdir dev-dri /dev/dri
listdir dev-kfd /dev/kfd
listdir sys-bus-usb /sys/bus/usb/devices

# --- kernel messages
run dmesg dmesg
run_sh dmesg-errors "dmesg 2>/dev/null | grep -iE 'error|fail|fault|panic|oops|warn|mce|ecc|edac|thermal|throttl|iommu|pcie|aer' | tail -n 500 || true"
if have journalctl; then
    run_sh journal-kernel "journalctl -k -b --no-pager 2>/dev/null | tail -n 3000 || true"
    run_sh journal-errors "journalctl -b -p warning --no-pager 2>/dev/null | tail -n 1000 || true"
else
    printf '# SKIPPED: journalctl not found\n' > "$RAW/journal-kernel.txt"
    printf '# SKIPPED: journalctl not found\n' > "$RAW/journal-errors.txt"
fi

# ---------------------------------------------------------------- extraction
kv() { # kv FILE KEY  (case-insensitive "key:" or "key=" first line)
    f=$1; k=$2
    [ -r "$f" ] || return 0
    grep -i -- "^[[:space:]]*$k[[:space:]]*[:=]" "$f" 2>/dev/null | head -n 1 | \
        sed 's/^[^:=]*[:=][[:space:]]*//' | tr -d '\r' | tr '\n' ' ' | sed 's/^[[:space:]]*//; s/[[:space:]]*$//'
}

lscpu_field() {
    [ -r "$RAW/lscpu.txt" ] || return 0
    sed -n "s/^$1:[[:space:]]*//p" "$RAW/lscpu.txt" 2>/dev/null | head -n 1 | tr -d '\r'
}

file_val() { # file_val FILE KEY=  -> value without quotes
    [ -r "$1" ] || return 0
    sed -n "s/^[[:space:]]*$2[[:space:]]*=[[:space:]]*//p" "$1" 2>/dev/null | head -n 1 | tr -d '"' | tr -d '\r'
}

first_noncomment() {
    [ -r "$1" ] || return 0
    grep -v '^[[:space:]]*#' "$1" 2>/dev/null | grep -v '^[[:space:]]*$' | head -n 1
}

# cmd_out FILE: first output line; distinguishes "command succeeded with empty
# output" from "command missing/failed" using the "# EXIT:" trailer.
cmd_out() {
    f=$1
    [ -r "$f" ] || return 0
    v=$(grep -v '^[[:space:]]*#' "$f" 2>/dev/null | grep -v '^[[:space:]]*$' | head -n 1)
    if [ -n "$v" ]; then
        printf '%s' "$v"
    elif grep -q '^# EXIT: 0' "$f" 2>/dev/null; then
        printf '（空）'
    fi
}

clean() { # single-line, escape pipes for markdown tables
    printf '%s' "${1:-}" | tr '\n' ' ' | sed 's/|/\\|/g'
}

show() {
    v=$(clean "${1:-}")
    if [ -n "$v" ]; then
        printf '%s' "$v"
    else
        printf '未获取/待填写'
    fi
}

OS_PRETTY=$(file_val /etc/os-release PRETTY_NAME)
[ -n "$OS_PRETTY" ] || OS_PRETTY=$(file_val /usr/lib/os-release PRETTY_NAME)
KERNEL=$(uname -r 2>/dev/null || true)
ARCH=$(uname -m 2>/dev/null || true)
DPKG_ARCH=$(first_noncomment "$RAW/dpkg-arch.txt")
DPKG_FOREIGN=$(cmd_out "$RAW/dpkg-foreign.txt")
INIT_COMM=$(first_noncomment "$RAW/init-comm.txt")
VIRT=$(first_noncomment "$RAW/systemd-detect-virt.txt")
UPTIME_VAL=$(first_noncomment "$RAW/uptime.txt")

CPU_MODEL=$(lscpu_field "Model name")
[ -n "$CPU_MODEL" ] || CPU_MODEL=$(kv "$RAW/proc-cpuinfo.txt" "cpu model")
[ -n "$CPU_MODEL" ] || CPU_MODEL=$(kv "$RAW/proc-cpuinfo.txt" "model name")
CPU_FAMILY=$(kv "$RAW/proc-cpuinfo.txt" "CPU Family")
CPU_STEPPING=$(kv "$RAW/proc-cpuinfo.txt" "stepping")
CPU_REVISION=$(kv "$RAW/proc-cpuinfo.txt" "CPU Revision")
CPU_ISA=$(kv "$RAW/proc-cpuinfo.txt" "ISA")
CPU_SOCKETS=$(lscpu_field "Socket(s)")
CPU_CORES_SOCKET=$(lscpu_field "Core(s) per socket")
CPU_THREADS_CORE=$(lscpu_field "Thread(s) per core")
CPU_TOTAL=$(lscpu_field "CPU(s)")
CPU_MAXMHZ=$(lscpu_field "CPU max MHz")
CPU_MHZ=$(lscpu_field "CPU MHz")
PROC_COUNT=$(grep -c '^processor' "$RAW/proc-cpuinfo.txt" 2>/dev/null)
[ -n "$PROC_COUNT" ] || PROC_COUNT=0
[ -n "$CPU_TOTAL" ] || CPU_TOTAL="$PROC_COUNT"
CPUFREQ_CUR=$(sed -n 's|.*/scaling_cur_freq=||p' "$RAW/cpufreq.txt" 2>/dev/null | head -n 1)
[ -n "$CPUFREQ_CUR" ] || CPUFREQ_CUR=$(sed -n 's|.*/cpuinfo_cur_freq=||p' "$RAW/cpufreq.txt" 2>/dev/null | head -n 1)

MEM_TOTAL=$(kv "$RAW/proc-meminfo.txt" "MemTotal")
MEM_AVAILABLE=$(kv "$RAW/proc-meminfo.txt" "MemAvailable")
MEM_FREE=$(kv "$RAW/proc-meminfo.txt" "MemFree")
DIMM_COUNT=$(grep -c '^[[:space:]]*Size:' "$RAW/dmidecode-memory.txt" 2>/dev/null)
[ -n "$DIMM_COUNT" ] || DIMM_COUNT=0
DMI_MEM_SUMMARY=$(grep -i -E '^[[:space:]]*(Size|Type|Speed|Configured Memory Speed|Manufacturer|Part Number|Error Correction Type):' "$RAW/dmidecode-memory.txt" 2>/dev/null | sed 's/^[[:space:]]*//' | sort -u | tr '\n' ';')
ECC_TYPE=$(grep -i -E 'Error Correction Type' "$RAW/dmidecode-memory.txt" 2>/dev/null | head -n 1 | sed 's/.*:[[:space:]]*//')
EDAC_CE=$(grep -h 'ce_count=' "$RAW/edac.txt" 2>/dev/null | tr '\n' ' ')
EDAC_UE=$(grep -h 'ue_count=' "$RAW/edac.txt" 2>/dev/null | tr '\n' ' ')

SYS_VENDOR=$(kv "$RAW/dmi-id.txt" "sys_vendor")
PRODUCT_NAME=$(kv "$RAW/dmi-id.txt" "product_name")
PRODUCT_VERSION=$(kv "$RAW/dmi-id.txt" "product_version")
BOARD_VENDOR=$(kv "$RAW/dmi-id.txt" "board_vendor")
BOARD_NAME=$(kv "$RAW/dmi-id.txt" "board_name")
BOARD_VERSION=$(kv "$RAW/dmi-id.txt" "board_version")
BIOS_VENDOR=$(kv "$RAW/dmi-id.txt" "bios_vendor")
BIOS_VERSION=$(kv "$RAW/dmi-id.txt" "bios_version")
BIOS_DATE=$(kv "$RAW/dmi-id.txt" "bios_date")
CHASSIS_TYPE=$(kv "$RAW/dmi-id.txt" "chassis_type")
SERIAL_NUMBER=$(kv "$RAW/dmi-id.txt" "product_serial")

if [ -d /sys/firmware/efi ]; then BOOT_MODE="UEFI (sysfs EFI runtime present)"; else BOOT_MODE="未检测到 /sys/firmware/efi（可能为 Legacy/BIOS 或固件未暴露 EFI runtime）"; fi
FW_PLATFORM_SIZE=$(cat /sys/firmware/efi/fw_platform_size 2>/dev/null | tr -d '\r')
EFI_BOOT_CURRENT=$(grep -i '^BootCurrent' "$RAW/efibootmgr-v.txt" 2>/dev/null | head -n 1)
EFI_BOOT_ORDER=$(grep -i '^BootOrder' "$RAW/efibootmgr-v.txt" 2>/dev/null | head -n 1)
SB_STATE=$(first_noncomment "$RAW/mokutil-sb.txt")
SECURE_BOOT_SYSFS=$(cat /sys/firmware/efi/secure_boot 2>/dev/null | tr -d '\r')

OE_RELEASE=$(first_noncomment "$RAW/openeuler-release.txt")
OPEN_EULER=no
case "$OS_PRETTY $OE_RELEASE" in
    *openEuler*|*Openeuler*|*openeuler*) OPEN_EULER=yes ;;
esac

# RPM package helpers (read-only snapshot from raw/rpm-qa.txt)
rpm_pkgs() {
    grep -v '^#' "$RAW/rpm-qa.txt" 2>/dev/null | grep -Ei "$1" | sort -u
}
count_lines() {
    printf '%s\n' "${1:-}" | grep -c . 2>/dev/null
}
brief() {
    printf '%s' "${1:-}" | tr '\n' ' ' | cut -c1-300
}
RPM_AVAILABLE=no
if [ -r "$RAW/rpm-qa.txt" ] && grep -q '^# EXIT: 0$' "$RAW/rpm-qa.txt" 2>/dev/null; then
    RPM_AVAILABLE=yes
fi
RPM_COUNT=$(grep -v '^#' "$RAW/rpm-qa.txt" 2>/dev/null | grep -c . 2>/dev/null)
[ -n "$RPM_COUNT" ] || RPM_COUNT=0
RPM_QEMU=$(rpm_pkgs 'qemu')
RPM_LIBVIRT=$(rpm_pkgs 'libvirt|virt-install|virt-viewer|libguestfs')
RPM_EDK2=$(rpm_pkgs 'edk2|ovmf')
RPM_FIRMWARE=$(rpm_pkgs 'firmware')
RPM_KERNEL=$(rpm_pkgs '^kernel')
RPM_DPKG=$(rpm_pkgs 'dpkg|apt')
RPM_IPMI=$(rpm_pkgs 'ipmi')
RPM_QEMU_COUNT=$(count_lines "$RPM_QEMU")
RPM_LIBVIRT_COUNT=$(count_lines "$RPM_LIBVIRT")
RPM_EDK2_COUNT=$(count_lines "$RPM_EDK2")
RPM_FIRMWARE_COUNT=$(count_lines "$RPM_FIRMWARE")
RPM_KERNEL_COUNT=$(count_lines "$RPM_KERNEL")
RPM_DPKG_COUNT=$(count_lines "$RPM_DPKG")
RPM_IPMI_COUNT=$(count_lines "$RPM_IPMI")
RPM_FIRMWARE_LOONG=$(printf '%s\n%s\n' "$RPM_EDK2" "$RPM_FIRMWARE" 2>/dev/null | grep -Ei 'loongarch|loong64' | sort -u)
FIRMWARE_FILES=$(grep -v '^#' "$RAW/firmware-files.txt" 2>/dev/null | head -n 20)
FIRMWARE_FILES_BRIEF=$(printf '%s' "$FIRMWARE_FILES" | tr '\n' ' ' | cut -c1-300)
FIRMWARE_PRESENT=no
if [ -n "$RPM_FIRMWARE_LOONG" ] || [ -n "$FIRMWARE_FILES" ]; then FIRMWARE_PRESENT=yes; fi

DEV_KVM_PRESENT=no
if [ -e /dev/kvm ]; then DEV_KVM_PRESENT=yes; fi
DEV_KVM_MODE=$(ls -l /dev/kvm 2>/dev/null | awk '{print $1, $3, $4}')
[ -n "$DEV_KVM_MODE" ] || DEV_KVM_MODE="不可读/不存在"
DEV_KVM_ACCESS="N/A"
if [ -e /dev/kvm ]; then
    if [ -r /dev/kvm ] && [ -w /dev/kvm ]; then
        DEV_KVM_ACCESS="当前用户可读写"
    elif [ -r /dev/kvm ] || [ -w /dev/kvm ]; then
        DEV_KVM_ACCESS="当前用户仅部分可访问"
    else
        DEV_KVM_ACCESS="当前用户不可读写"
    fi
fi
VIRT_FLAG=$(lscpu_field "Virtualization")
HYPERVISOR_FLAG=$(lscpu_field "Hypervisor vendor")
[ -n "$HYPERVISOR_FLAG" ] || HYPERVISOR_FLAG=$(lscpu_field "Hypervisor")
CPU_VIRT_FLAGS=$(grep -v '^#' "$RAW/cpu-virt-flags.txt" 2>/dev/null | head -n 5 | tr '\n' ';')
KVM_MODULES=$(grep -v '^#' "$RAW/lsmod-kvm.txt" 2>/dev/null | head -n 8 | tr '\n' ';')
KVM_SYSFS=no
if [ -d /sys/module/kvm ]; then KVM_SYSFS=yes; fi
VIRT_VALIDATE_EXIT=$(sed -n 's/^# EXIT: //p' "$RAW/virt-host-validate-qemu.txt" 2>/dev/null | tail -n 1)
case "$VIRT_VALIDATE_EXIT" in
    0) VIRT_VALIDATE_STATUS="PASS (exit 0)" ;;
    127) VIRT_VALIDATE_STATUS="未安装/未执行 (exit 127)" ;;
    '') VIRT_VALIDATE_STATUS="未获取" ;;
    *) VIRT_VALIDATE_STATUS="WARN/FAIL (exit $VIRT_VALIDATE_EXIT)" ;;
esac
VIRT_VALIDATE_FAILS=$(grep -Ei 'FAIL|WARN' "$RAW/virt-host-validate-qemu.txt" 2>/dev/null | head -n 5 | tr '\n' ';')
QEMU_LA64_BIN=""
if have qemu-system-loongarch64; then
    QEMU_LA64_BIN="qemu-system-loongarch64"
elif have qemu-system-loongarch; then
    QEMU_LA64_BIN="qemu-system-loongarch"
fi
QEMU_LA64_VER=$(cmd_out "$RAW/qemu-system-loongarch64-version.txt")
[ -n "$QEMU_LA64_VER" ] || QEMU_LA64_VER=$(cmd_out "$RAW/qemu-system-loongarch-version.txt")
QEMU_IMG_VER=$(cmd_out "$RAW/qemu-img-version.txt")
QEMU_ACCEL_HELP=$(grep -v '^#' "$RAW/qemu-loongarch64-accel-help.txt" 2>/dev/null | head -n 5 | tr '\n' ';')
VIRSH_VER=$(cmd_out "$RAW/virsh-version.txt")
VIRT_INSTALL_VER=$(cmd_out "$RAW/virt-install-version.txt")
LIBVIRT_STATE=$(grep -v '^#' "$RAW/libvirt-state.txt" 2>/dev/null | tr '\n' ';' | cut -c1-300)
LIBVIRT_RUNNING="no"
if grep -q 'libvirtd_process=yes\|virtqemud_process=yes\|virtproxyd_process=yes' "$RAW/libvirt-state.txt" 2>/dev/null; then
    LIBVIRT_RUNNING="yes"
fi
DF_ROOT_LINE=$(grep -v '^#' "$RAW/df-root.txt" 2>/dev/null | tail -n +2 | head -n 1)
DF_LIBVIRT_LINES=$(grep -v '^#' "$RAW/df-libvirt.txt" 2>/dev/null | tail -n +2 | head -n 6 | tr '\n' ';')
ROOT_FREE_KB=$(grep -v '^#' "$RAW/df-root-kb.txt" 2>/dev/null | awk 'NR==2 {print $4}')
M1VM_DISK_OK="unknown"
if [ -n "$ROOT_FREE_KB" ]; then
    if [ "$ROOT_FREE_KB" -ge 20971520 ] 2>/dev/null; then M1VM_DISK_OK="yes"; else M1VM_DISK_OK="no"; fi
fi
M1VM_MISSING=""
if [ ! -e /dev/kvm ]; then M1VM_MISSING="$M1VM_MISSING /dev/kvm"; fi
if [ -z "$QEMU_LA64_BIN" ]; then M1VM_MISSING="$M1VM_MISSING qemu-system-loongarch64/qemu-system-loongarch"; fi
if ! have qemu-img; then M1VM_MISSING="$M1VM_MISSING qemu-img"; fi
M1VM_MISSING=$(printf '%s' "$M1VM_MISSING" | sed 's/^ *//; s/  */ /g')
if [ -z "$M1VM_MISSING" ]; then
    M1VM_READY="基础组件齐全（/dev/kvm、QEMU loongarch、qemu-img）；可先 direct QEMU 启动 kernel+initramfs"
else
    M1VM_READY="缺少：$M1VM_MISSING"
fi
M1VM_RECOMMENDED=""
if [ -z "$VIRSH_VER" ]; then M1VM_RECOMMENDED="$M1VM_RECOMMENDED libvirt/virsh"; fi
if [ -z "$VIRT_INSTALL_VER" ]; then M1VM_RECOMMENDED="$M1VM_RECOMMENDED virt-install"; fi
if [ "$FIRMWARE_PRESENT" = no ]; then M1VM_RECOMMENDED="$M1VM_RECOMMENDED LoongArch-UEFI-firmware(如需UEFI)"; fi
if [ "$M1VM_DISK_OK" = no ]; then M1VM_RECOMMENDED="$M1VM_RECOMMENDED 根分区可用空间<20GiB(如镜像放根分区)"; fi
if [ -n "$VIRSH_VER" ] && [ "$LIBVIRT_RUNNING" = no ]; then M1VM_RECOMMENDED="$M1VM_RECOMMENDED libvirt服务未运行(需用户批准后启动)"; fi
M1VM_RECOMMENDED=$(printf '%s' "$M1VM_RECOMMENDED" | sed 's/^ *//; s/  */ /g')
[ -n "$M1VM_RECOMMENDED" ] || M1VM_RECOMMENDED="无"

LSBLK_SUMMARY=$(grep -v '^#' "$RAW/lsblk.txt" 2>/dev/null | head -n 25)
NVME_SUMMARY=$(grep -v '^#' "$RAW/nvme-list.txt" 2>/dev/null | head -n 20)
MDSTAT_SUMMARY=$(first_noncomment "$RAW/proc-mdstat.txt")
MDADM_SCAN=$(cmd_out "$RAW/mdadm-detail-scan.txt")
DM_TREE=$(cmd_out "$RAW/dmsetup-tree.txt")
RAID_TOOLS=$(cmd_out "$RAW/raid-vendor-tools.txt")
STORAGE_PCI=$(grep -v '^#' "$RAW/lspci-storage.txt" 2>/dev/null | head -n 30)

IP_LINK_SUMMARY=$(grep -v '^#' "$RAW/ip-link-brief.txt" 2>/dev/null | head -n 30)
IP_ADDR_SUMMARY=$(grep -v '^#' "$RAW/ip-addr-brief.txt" 2>/dev/null | head -n 40)
IP_ROUTE_SUMMARY=$(grep -v '^#' "$RAW/ip-route.txt" 2>/dev/null | head -n 20)
NETWORK_PCI=$(grep -v '^#' "$RAW/lspci-network.txt" 2>/dev/null | head -n 30)

BMC_MC=$(grep -v '^#' "$RAW/ipmitool-mc-info.txt" 2>/dev/null | grep -v '^$' | head -n 15)
BMC_LAN=$(grep -v '^#' "$RAW/ipmitool-lan-print.txt" 2>/dev/null | head -n 40)
BMC_DMI=$(grep -v '^#' "$RAW/dmidecode-ipmi.txt" 2>/dev/null | head -n 25)

# ---------------------------------------------------------------- report
{
cat <<EOF
# 龙芯服务器硬件信息采集报告

> 由 \`scripts/test/collect-hardware.sh\`（版本 ${SCRIPT_VERSION}）自动生成。
> 采集时间（UTC）：${TS}；主机名：${HOST}；运行用户：$(id -un 2>/dev/null || echo unknown)（uid=$(id -u 2>/dev/null || echo unknown)）。
> **注意：本报告是采集时刻的只读快照；尚未在真实龙芯服务器上验证。**
> 报告可能包含序列号、MAC、IP、固件信息，请按内部资料管理。

## 0. 一页速览

| 字段 | 自动采集值 | 人工确认 |
|---|---|---|
| 系统 | $(show "$OS_PRETTY") |  |
| 内核 | $(show "$KERNEL") |  |
| 架构 / dpkg 架构 | $(show "$ARCH") / $(show "$DPKG_ARCH") |  |
| 启动方式 | $(show "$BOOT_MODE") |  |
| CPU 型号 | $(show "$CPU_MODEL") |  |
| CPU 家族 / 步进 | $(show "$CPU_FAMILY") / $(show "$CPU_STEPPING") |  |
| 逻辑CPU / 每核线程 / 插槽 | $(show "$CPU_TOTAL") / $(show "$CPU_THREADS_CORE") / $(show "$CPU_SOCKETS") |  |
| 内存总量 | $(show "$MEM_TOTAL") |  |
| ECC 类型 | $(show "$ECC_TYPE") |  |
| 主板 | $(show "$BOARD_VENDOR") $(show "$BOARD_NAME") $(show "$BOARD_VERSION") |  |
| BIOS/固件 | $(show "$BIOS_VENDOR") $(show "$BIOS_VERSION") $(show "$BIOS_DATE") |  |
| 是否 UEFI | $(show "$BOOT_MODE") |  |
| Secure Boot | $(show "$SB_STATE") |  |
| BMC/IPMI | 见第 8 节 |  |

## 1. 当前系统与启动

| 字段 | 值 | 来源 |
|---|---|---|
| 发行版 | $(show "$OS_PRETTY") | /etc/os-release |
| 内核 | $(show "$KERNEL") | uname -r |
| 架构 | $(show "$ARCH") | uname -m |
| dpkg 架构 | $(show "$DPKG_ARCH") | dpkg --print-architecture |
| 外来架构 | $(show "$DPKG_FOREIGN") | dpkg --print-foreign-architectures |
| init (PID 1) | $(show "$INIT_COMM") | /proc/1/comm |
| 虚拟化 | $(show "$VIRT") | systemd-detect-virt |
| 运行时长 | $(show "$UPTIME_VAL") | uptime |
| 启动方式 | $(show "$BOOT_MODE") | /sys/firmware/efi |
| EFI platform size | $(show "$FW_PLATFORM_SIZE") | /sys/firmware/efi/fw_platform_size |
| EFI BootCurrent | $(show "$EFI_BOOT_CURRENT") | efibootmgr -v |
| EFI BootOrder | $(show "$EFI_BOOT_ORDER") | efibootmgr -v |
| 内核命令行 | $(show "$(first_noncomment "$RAW/cmdline.txt")") | /proc/cmdline |

\`\`\`
$OS_PRETTY
\`\`\`

## 2. CPU

| 字段 | 值 | 来源 |
|---|---|---|
| 型号 | $(show "$CPU_MODEL") | lscpu / /proc/cpuinfo |
| 家族 | $(show "$CPU_FAMILY") | /proc/cpuinfo |
| 步进 (stepping) | $(show "$CPU_STEPPING") | /proc/cpuinfo |
| CPU Revision | $(show "$CPU_REVISION") | /proc/cpuinfo |
| ISA | $(show "$CPU_ISA") | /proc/cpuinfo |
| 逻辑 CPU 总数 | $(show "$CPU_TOTAL") | lscpu |
| 插槽数 | $(show "$CPU_SOCKETS") | lscpu |
| 每插槽核心数 | $(show "$CPU_CORES_SOCKET") | lscpu |
| 每核心线程数 | $(show "$CPU_THREADS_CORE") | lscpu |
| 最高频率 (MHz) | $(show "$CPU_MAXMHZ") | lscpu |
| 当前频率 (MHz) | $(show "$CPU_MHZ") | lscpu |
| cpufreq scaling_cur_freq | $(show "$CPUFREQ_CUR") | sysfs |
| /proc/cpuinfo processor 行数 | $(show "$PROC_COUNT") | /proc/cpuinfo |

\`\`\`
$(grep -v '^#' "$RAW/proc-cpuinfo.txt" 2>/dev/null | head -n 40)
\`\`\`

## 3. 内存与 ECC

| 字段 | 值 | 来源 |
|---|---|---|
| MemTotal | $(show "$MEM_TOTAL") | /proc/meminfo |
| MemAvailable | $(show "$MEM_AVAILABLE") | /proc/meminfo |
| DIMM 条目数 | $(show "$DIMM_COUNT") | dmidecode -t memory |
| ECC 类型 | $(show "$ECC_TYPE") | dmidecode -t memory |
| EDAC ce_count | $(show "$EDAC_CE") | /sys/devices/system/edac |
| EDAC ue_count | $(show "$EDAC_UE") | /sys/devices/system/edac |

DIMM 摘要（dmidecode，去重）：$(show "$DMI_MEM_SUMMARY")

> 注意：LoongArch 固件/DMI 可能不提供完整 DIMM 信息；EDAC 驱动可能未包含在 6.8 内核中。
> 若上表为空，需要结合 \`dmidecode -t memory\`、\`lshw -class memory\` 和串口日志人工确认。

## 4. 主板、固件与 UEFI

| 字段 | 值 |
|---|---|
| 整机厂商/型号 | $(show "$SYS_VENDOR") / $(show "$PRODUCT_NAME") $(show "$PRODUCT_VERSION") |
| 序列号 | $(show "$SERIAL_NUMBER") |
| 主板厂商/型号/版本 | $(show "$BOARD_VENDOR") / $(show "$BOARD_NAME") / $(show "$BOARD_VERSION") |
| BIOS 厂商/版本/日期 | $(show "$BIOS_VENDOR") / $(show "$BIOS_VERSION") / $(show "$BIOS_DATE") |
| 机箱类型 | $(show "$CHASSIS_TYPE") |
| Secure Boot | $(show "$SB_STATE")（sysfs secure_boot=$(show "$SECURE_BOOT_SYSFS")） |

\`\`\`
$(grep -v '^#' "$RAW/dmidecode-bios.txt" 2>/dev/null | head -n 25)
\`\`\`

固件/UEFI 的完整证据见 \`raw/firmware-sysfs.txt\`、\`raw/efibootmgr-v.txt\`、\`raw/dmidecode-bios.txt\`、\`raw/bootctl-status.txt\`。
是否需要更新主板固件：**待人工确认**（参考 <https://github.com/loongson/Firmware>，不要在未确认前刷写）。

## 5. 磁盘、NVMe、RAID/HBA

\`\`\`
$LSBLK_SUMMARY
\`\`\`

NVMe：

\`\`\`
$NVME_SUMMARY
\`\`\`

| 字段 | 值 | 来源 |
|---|---|---|
| /proc/mdstat 摘要 | $(show "$MDSTAT_SUMMARY") | /proc/mdstat |
| mdadm --detail --scan | $(show "$MDADM_SCAN") | mdadm |
| device-mapper 树 | $(show "$DM_TREE") | dmsetup |
| 检测到的 RAID/HBA 厂商工具 | $(show "$RAID_TOOLS") | command -v（未执行） |

存储控制器 PCI（摘要）：

\`\`\`
$STORAGE_PCI
\`\`\`

完整证据：\`raw/lsblk.txt\`、\`raw/blockdev-report.txt\`、\`raw/blkid.txt\`、\`raw/fdisk-l.txt\`、\`raw/parted-l.txt\`、\`raw/nvme-list.txt\`、\`raw/nvme-list-subsys.txt\`、\`raw/mdadm-detail-scan.txt\`、\`raw/dmsetup-info.txt\`、\`raw/lspci-storage.txt\`。

> 厂商 RAID 工具只记录是否存在，脚本不自动执行；需要人工确认控制器型号、固件版本、RAID 级别和成员盘后，再按厂商文档只读查询。

## 6. 网络

\`\`\`
$IP_LINK_SUMMARY
$IP_ADDR_SUMMARY
$IP_ROUTE_SUMMARY
\`\`\`

网络控制器 PCI（摘要）：

\`\`\`
$NETWORK_PCI
\`\`\`

| 字段 | 值 | 来源 |
|---|---|---|
| /etc/resolv.conf | $(show "$(grep -v '^#' "$RAW/resolv-conf.txt" 2>/dev/null | tr '\n' ' ' | cut -c1-300)") | /etc/resolv.conf |
| /etc/hostname | $(show "$(first_noncomment "$RAW/hostname-file.txt")") | /etc/hostname |

每个网卡的 \`ethtool\` 与 \`ethtool -i\` 输出在 \`raw/ethtool-*.txt\`；配置文件见 \`raw/netplan-config.txt\`、\`raw/systemd-network-config.txt\`、\`raw/interfaces-file.txt\`。
NetworkManager 连接文件目录只列文件名（\`raw/etc-NetworkManager-connections.txt\`），不读取可能含密钥的内容。

## 7. 其他设备

| 项目 | 值 / 证据 |
|---|---|
| GPU/显示控制器 | \`raw/lspci-vga.txt\`、\`raw/lspci-display.txt\` |
| NVIDIA | \`raw/nvidia-smi.txt\` |
| /dev/dri | \`raw/dev-dri.txt\` |
| USB | \`raw/lsusb.txt\`、\`raw/sys-bus-usb.txt\` |
| PCI 全量 | \`raw/lspci.txt\` |
| TPM | \`raw/tpm-devices.txt\`、\`raw/dev-tpm.txt\` |
| 传感器 | \`raw/sensors.txt\` |

## 8. BMC / IPMI / 管理口

\`\`\`
$BMC_MC
\`\`\`

\`\`\`
$BMC_LAN
\`\`\`

\`\`\`
$BMC_DMI
\`\`\`

完整证据：\`raw/ipmitool-mc-info.txt\`、\`raw/ipmitool-lan-print.txt\`、\`raw/ipmitool-fru.txt\`、\`raw/ipmitool-sel-info.txt\`、\`raw/dmidecode-ipmi.txt\`、\`raw/dev-ipmi.txt\`。
若没有 BMC 或未安装 ipmitool，相关文件会记录命令缺失或权限错误；这属于待确认项，不是脚本失败。

## 9. 内核日志与告警

- 完整 dmesg：\`raw/dmesg.txt\`
- 关键字过滤（error/fail/ECC/EDAC/PCIe/thermal 等）：\`raw/dmesg-errors.txt\`
- journal（若存在）：\`raw/journal-kernel.txt\`、\`raw/journal-errors.txt\`

\`\`\`
$(grep -v '^#' "$RAW/dmesg-errors.txt" 2>/dev/null | head -n 30)
\`\`\`

## 10. 人工确认清单（脚本无法可靠判断）

- [ ] CPU 型号/步进与主板固件是否匹配，是否已是最新固件：________
- [ ] 内存条数/容量/频率/ECC 类型：________
- [ ] RAID/HBA 控制器型号、固件、RAID 级别、成员盘：________
- [ ] NVMe/SATA/SAS 磁盘型号、容量、健康状态：________
- [ ] 网卡型号、驱动、链路速率、BMC 管理口 IP：________
- [ ] 当前系统来源（Debian loong64 / Loongnix / 其他）与版本：________
- [ ] 是否要求 Secure Boot：________
- [ ] 目标启动方式（UEFI/ESP + GRUB/systemd-boot）：________
- [ ] 是否有第二台 LoongArch 测试机：________
- [ ] 是否有 x86_64 构建管理机：________
- [ ] 计划部署的业务软件（数据库/容器/Java 等）：________
- [ ] 是否允许后续进行重启、压力、故障注入等破坏性测试：________

## 11. 原始证据索引

| 文件 | 字节 |
|---|---:|
EOF
for f in "$RAW"/*.txt; do
    [ -e "$f" ] || continue
    printf '| raw/%s | %s |\n' "${f##*/}" "$(wc -c < "$f" 2>/dev/null | tr -d ' ')"
done
cat <<'EOF'

---

采集结束。请把整个输出目录打包回传，并记录 `sha256sum`。
EOF
} > "$REPORT"

# summary.txt (machine-readable)
{
    printf 'script_version=%s\n' "$SCRIPT_VERSION"
    printf 'collected_utc=%s\n' "$TS"
    printf 'hostname=%s\n' "$HOST"
    printf 'os=%s\n' "$OS_PRETTY"
    printf 'kernel=%s\n' "$KERNEL"
    printf 'arch=%s\n' "$ARCH"
    printf 'dpkg_arch=%s\n' "$DPKG_ARCH"
    printf 'boot_mode=%s\n' "$BOOT_MODE"
    printf 'cpu_model=%s\n' "$CPU_MODEL"
    printf 'cpu_family=%s\n' "$CPU_FAMILY"
    printf 'cpu_stepping=%s\n' "$CPU_STEPPING"
    printf 'cpu_total=%s\n' "$CPU_TOTAL"
    printf 'cpu_cores_per_socket=%s\n' "$CPU_CORES_SOCKET"
    printf 'cpu_threads_per_core=%s\n' "$CPU_THREADS_CORE"
    printf 'mem_total=%s\n' "$MEM_TOTAL"
    printf 'ecc_type=%s\n' "$ECC_TYPE"
    printf 'board=%s %s\n' "$BOARD_VENDOR" "$BOARD_NAME"
    printf 'bios=%s %s %s\n' "$BIOS_VENDOR" "$BIOS_VERSION" "$BIOS_DATE"
    printf 'secure_boot=%s\n' "$SB_STATE"
    printf 'report=%s\n' "$REPORT"
} > "$SUMMARY"

printf 'done: %s\n' "$REPORT"
printf 'summary: %s\n' "$SUMMARY"
printf 'raw files: %s\n' "$(ls "$RAW" 2>/dev/null | wc -l | tr -d ' ')"
if [ "$UID_NOW" -ne 0 ] 2>/dev/null; then
    printf 'note: not root; dmidecode/ipmitool/smartctl sections may be incomplete. Re-run with sudo for full evidence.\n' >&2
fi
printf 'note: NOT verified on real LoongArch hardware; review section 10 manually.\n' >&2
exit 0
