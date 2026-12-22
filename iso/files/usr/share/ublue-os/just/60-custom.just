# Portado do Bazzite (96-bazzite-anticheat.just) p/ FedoraPI/bootc: kargs via grubby + fragmento cmdline.d (dura entre updates bootc), em vez de rpm-ostree kargs.
# Check whether this system meets the requirements of Easy Anti-Cheat Linux v2 (Fortnite and other EAC v2 games). --set-kargs or --unset-kargs adds or removes EAC's kernel arguments
[group("gaming")]
[positional-arguments]
check-anticheat ACTION="":
    #!/usr/bin/pkexec /usr/bin/bash
    set -uo pipefail
    source /usr/lib/ujust/ujust.sh

    # Epic's Linux setup steps, including Bazzite's kernel arguments
    REQUIREMENTS_URL="https://www.easy.ac/support/articles#linux-setup"
    # The signing keys EAC Linux v2 treats as well-known come from https://onlineservices.epicgames.com/news/introducing-easy-anti-cheat-linux-v2
    WELL_KNOWN_KEYS='Canonical Ltd\. Master Certificate Authority|Fedora Secure Boot CA|Universal Blue|Debian Secure Boot CA|openSUSE Secure Boot CA|SUSE Linux Enterprise Secure Boot CA|Rocky Linux Secure Boot Root CA|Microsoft (Corporation )?UEFI CA|AlmaLinux Secure Boot CA'

    PASSED=0
    FAILED=0
    SKIPPED=0
    pass() {
        printf '%s[PASS]%s %s\n' "${green}${bold}" "${normal}" "$1"
        [[ -n ${2:-} ]] && printf '       %s\n' "$2"
        PASSED=$((PASSED + 1))
    }
    fail() {
        printf '%s[FAIL]%s %s\n' "${red}${bold}" "${normal}" "$1"
        [[ -n ${2:-} ]] && printf '       %s\n' "$2"
        FAILED=$((FAILED + 1))
    }
    skip() {
        printf '%s[SKIP]%s %s\n' "${yellow}${bold}" "${normal}" "$1"
        [[ -n ${2:-} ]] && printf '       %s\n' "$2"
        SKIPPED=$((SKIPPED + 1))
    }

    CMDLINE=()
    read -ra CMDLINE </proc/cmdline
    has_karg() {
        local arg
        for arg in "${CMDLINE[@]}"; do
            [[ $arg == "$1" ]] && return 0
        done
        return 1
    }

    RYZENADJ_HANDHELD=0
    # Devices that need RyzenAdj require special handling.
    if /usr/libexec/hwsupport/powerstation-hardware &>/dev/null; then
        RYZENADJ_HANDHELD=1
    fi

    SB_STATE=$(mokutil --sb-state 2>&1)
    SECURE_BOOT=0
    [[ $SB_STATE == *"SecureBoot enabled"* && $SB_STATE != *"validation is disabled"* ]] && SECURE_BOOT=1
    KERNEL="/usr/lib/modules/$(uname -r)/vmlinuz"
    # Kernel taint flags, or empty if they can't be read. 8192 means an unsigned module was loaded
    TAINTED=$(cat /proc/sys/kernel/tainted 2>/dev/null)
    [[ $TAINTED =~ ^[0-9]+$ ]] || TAINTED=""

    echo "${bold}Easy Anti-Cheat Linux v2 readiness check${normal}"
    echo "Requirements: ${REQUIREMENTS_URL}"
    echo

    # --set-kargs and --unset-kargs run every check, then change the kernel arguments for the next boot
    ACTION=${1:-}
    if [[ -n $ACTION && $ACTION != --set-kargs && $ACTION != --unset-kargs ]]; then
        echo "${red}${bold}Unknown option '${ACTION}'.${normal} Use --set-kargs or --unset-kargs, or nothing to run the check."
        exit 1
    fi
    EAC_KARGS=(lockdown=integrity iommu.passthrough=0 intel_iommu=on sysctl.kernel.kexec_load_disabled=1)
    CONFLICTING_KARGS=(iommu=pt iommu.passthrough=1 amd_iommu=pt lockdown=confidentiality)
    # These are usually there because the hardware has trouble with the IOMMU on, so --set-kargs never removes them
    IOMMU_OFF_KARGS=(iommu=off amd_iommu=off intel_iommu=off)
    NEXT=()
    next_has() {
        local arg
        for arg in "${NEXT[@]}"; do
            [[ $arg == "$1" ]] && return 0
        done
        return 1
    }
    refuse() {
        echo "${red}${bold}${1}${normal}"
        exit 1
    }

    # Why --set-kargs can't run here, if anything
    set_kargs_blocker() {
        if /usr/libexec/hwsupport/valve-hardware &>/dev/null; then
            echo "This device's firmware doesn't fully support Secure Boot yet."
        elif (( RYZENADJ_HANDHELD )); then
            echo "This device needs RyzenAdj for TDP control, and kernel lockdown can break that."
        elif (( ! SECURE_BOOT )); then
            echo "Secure Boot is off, and with it off lockdown stops FedoraPI's signed akmods drivers, like NVIDIA's, from loading. Run 'ujust enroll-secure-boot-key', reboot, enable Secure Boot, then run this again."
        elif [[ -z $TAINTED ]] || (( TAINTED & 8192 )); then
            # Unsigned modules only load while signatures aren't enforced, and lockdown would stop them after a reboot
            echo "Unsigned kernel modules have been loaded during this boot, and lockdown would stop them from loading."
        fi
    }

    # What --set-kargs or --unset-kargs ($1) would change, in KARGS_FIX. They change the next boot's kernel
    # arguments, so this works from what grubby reports for the next boot, and fails if grubby can't say.
    # Also sets IOMMU_OFF (kargs that stop --set-kargs) and KARGS_KEPT (kargs --unset-kargs leaves for VFIO)
    plan_kargs() {
        local next_kargs arg lsms last_lsm next_set now_set vfio=0
        local lsm_args=() next_lsm=()
        KARGS_FIX=()
        KARGS_KEPT=()
        IOMMU_OFF=()
        REBOOT_PENDING=0
        # bootc: os args do próximo boot vivem nas entradas BLS (grubby);
        # rpm-ostree kargs não é o mecanismo aqui.
        next_kargs=$(grubby --info=DEFAULT 2>/dev/null | sed -n 's/^options="\(.*\)"$/\1/p' | head -1)
        if [[ -z $next_kargs ]]; then
            local ent
            ent=$(grep -rl "vmlinuz-$(uname -r)" /boot/loader/entries/*.conf 2>/dev/null | head -1)
            [[ -n $ent ]] && next_kargs=$(sed -n 's/^options //p' "$ent" | head -1)
        fi
        [[ -n $next_kargs ]] || return 1
        read -ra NEXT <<<"$next_kargs"
        for arg in "${NEXT[@]}" "${CMDLINE[@]}"; do
            [[ $arg == lsm=* ]] && lsm_args+=("$arg")
        done
        for arg in "${NEXT[@]}"; do
            [[ $arg == lsm=* ]] && next_lsm+=("$arg")
            [[ $arg == rd.driver.pre=vfio-pci || $arg == vfio_pci.ids=* ]] && vfio=1
        done
        # A change to these that this boot doesn't have yet means a reboot is still pending
        for arg in "${EAC_KARGS[@]}" "${CONFLICTING_KARGS[@]}" "${IOMMU_OFF_KARGS[@]}" "${lsm_args[@]}"; do
            next_set=0
            now_set=0
            next_has "$arg" && next_set=1
            has_karg "$arg" && now_set=1
            (( next_set == now_set )) || REBOOT_PENDING=1
        done
        if [[ $1 == --unset-kargs ]]; then
            for arg in "${EAC_KARGS[@]}"; do
                next_has "$arg" || continue
                # VFIO passthrough needs the IOMMU on, so leave it for setups that use it
                if (( vfio )) && [[ $arg == intel_iommu=on ]]; then
                    KARGS_KEPT+=("$arg")
                else
                    KARGS_FIX+=("--delete-if-present=${arg}")
                fi
            done
            return 0
        fi
        for arg in "${IOMMU_OFF_KARGS[@]}"; do
            next_has "$arg" && IOMMU_OFF+=("$arg")
        done
        for arg in "${CONFLICTING_KARGS[@]}"; do
            next_has "$arg" && KARGS_FIX+=("--delete-if-present=${arg}")
        done
        for arg in "${EAC_KARGS[@]}"; do
            next_has "$arg" || KARGS_FIX+=("--append-if-missing=${arg}")
        done
        # The BPF LSM. lsm= replaces the kernel's whole default list, so only add bpf to an lsm= that's
        # already there, in place of the next boot's ones (the kernel uses the last)
        lsms=$(cat /sys/kernel/security/lsm 2>/dev/null)
        if [[ -n $lsms && ,$lsms, != *,bpf,* ]] && (( ${#next_lsm[@]} )) && [[ ,${next_lsm[-1]#lsm=}, != *,bpf,* ]]; then
            last_lsm=${next_lsm[-1]#lsm=}
            for arg in "${next_lsm[@]}"; do
                KARGS_FIX+=("--delete-if-present=${arg}")
            done
            KARGS_FIX+=("--append-if-missing=lsm=${last_lsm:+${last_lsm},}bpf")
        fi
    }

    # Aplica KARGS_FIX (--append-if-missing=X / --delete-if-present=X):
    # 1) grubby nas entradas BLS atuais (vale no próximo boot);
    # 2) fragmento /etc/kernel/cmdline.d/20-anticheat.conf (dura entre
    #    updates bootc, que regeneram as entradas a partir dos fragmentos).
    apply_kargs_fix() {
        local arg val
        for arg in "${KARGS_FIX[@]}"; do
            case $arg in
                --append-if-missing=*)
                    val=${arg#--append-if-missing=}
                    grubby --update-kernel=ALL --args="$val" || return 1
                    ;;
                --delete-if-present=*)
                    val=${arg#--delete-if-present=}
                    grubby --update-kernel=ALL --remove-args="$val" || return 1
                    ;;
            esac
        done
        local frag=/etc/kernel/cmdline.d/20-anticheat.conf tmp
        tmp=$(mktemp)
        {
            echo "# Kernel arguments do EAC Linux v2 (gerenciado por 'ujust check-anticheat')"
            if [[ $ACTION == --set-kargs ]]; then
                printf '%s\n' "${EAC_KARGS[@]}"
                for arg in "${KARGS_FIX[@]}"; do
                    [[ $arg == --append-if-missing=lsm=* ]] && echo "${arg#--append-if-missing=}"
                done
            elif [[ -f $frag ]]; then
                grep -v -x -F -f <(printf '%s\n' "${EAC_KARGS[@]}") "$frag" || true
            fi
        } > "$tmp"
        if [[ $ACTION == --unset-kargs ]] && ! grep -qE '^[a-z]' "$tmp"; then
            rm -f "$frag"
        else
            install -m 644 "$tmp" "$frag"
        fi
        rm -f "$tmp"
    }

    # --set-kargs or --unset-kargs, once the checks have run
    kargs_action() {
        local blocker prompt reboot_note=""
        echo
        if [[ $ACTION == --set-kargs ]]; then
            blocker=$(set_kargs_blocker)
            [[ -z $blocker ]] || refuse "Can't set EAC's kernel arguments. ${blocker}"
        fi
        plan_kargs "$ACTION" || refuse "Couldn't read the next boot's kernel arguments from grubby. Nothing was changed."
        if [[ $ACTION == --set-kargs ]] && (( ${#IOMMU_OFF[@]} )); then
            refuse "Can't set EAC's kernel arguments. The IOMMU is turned off with ${IOMMU_OFF[*]}, which is usually there because this hardware has trouble with it on. If you're sure it's safe, remove them first with 'grubby --update-kernel=ALL --remove-args=$(IFS=' '; echo "${IOMMU_OFF[*]}")', reboot, then run this again."
        fi
        (( REBOOT_PENDING )) && reboot_note=" Reboot to apply the pending kernel arguments."
        (( ${#KARGS_KEPT[@]} )) && echo "Keeping ${KARGS_KEPT[*]}, which VFIO passthrough needs."
        if (( ! ${#KARGS_FIX[@]} )); then
            if [[ $ACTION == --set-kargs ]]; then
                echo "EAC's kernel arguments are already set.${reboot_note}"
            elif (( ${#KARGS_KEPT[@]} )); then
                echo "None of EAC's other kernel arguments are set.${reboot_note}"
            else
                echo "None of EAC's kernel arguments are set.${reboot_note}"
            fi
            exit 0
        fi
        prompt="Set EAC's kernel arguments? [y/N] "
        [[ $ACTION == --unset-kargs ]] && prompt="Remove EAC's kernel arguments? EAC Linux v2 games won't run without them. [y/N] "
        echo "This will run: grubby --update-kernel=ALL (${KARGS_FIX[*]}) + /etc/kernel/cmdline.d/20-anticheat.conf"
        if [[ " ${KARGS_FIX[*]} " == *" --append-if-missing=lockdown=integrity "* ]]; then
            echo "Lockdown also turns off hibernation, and blocks tools that write to /dev/mem, /dev/port or CPU registers, like undervolting and some fan control tools."
        fi
        printf '%s' "$prompt"
        REPLY=""
        read -r REPLY
        # Without a terminal there's no Enter to end the prompt line
        [[ -t 0 ]] || echo
        if [[ ! ${REPLY,,} =~ ^y(es)?$ ]]; then
            echo "Cancelled. Nothing was changed."
            exit 0
        fi
        apply_kargs_fix || refuse "grubby couldn't change the kernel arguments. Nothing was changed."
        echo "Done. Reboot to apply, then run 'ujust check-anticheat' to check."
        if [[ $ACTION == --set-kargs ]]; then
            echo "If it doesn't boot, hold Shift or press Esc as it starts to open the boot menu, pick the previous entry, then run 'ujust check-anticheat --unset-kargs'."
        fi
        exit 0
    }

    if /usr/libexec/hwsupport/valve-hardware; then
        fail "Supported hardware" "This device's firmware doesn't fully support Secure Boot yet. Do not enable it, as it can stop the device from booting. Contact the manufacturer about a firmware update."
        [[ -n $ACTION ]] && kargs_action
        exit 0
    fi

    # 1. Secure Boot, booted only with well-known keys
    if (( SECURE_BOOT )); then
        pass "Secure Boot enabled"
    else
        fail "Secure Boot enabled" "Enable Secure Boot in your BIOS (mokutil says: ${SB_STATE//$'\n'/ })"
        # FedoraPI's OGC kernel is only signed with the Universal Blue key, so shim won't boot it until that key is enrolled
        printf '       %s\n' "Before you turn it on, run 'ujust enroll-secure-boot-key' and reboot to enroll Bazzite's key, or this system won't boot."
        printf '       %s\n' "Follow this guide to set it up: https://docs.bazzite.gg/General/Installation_Guide/secure_boot/"
    fi

    MOK_DIR=$(mktemp -d)
    trap 'rm -rf "$MOK_DIR"' EXIT
    # mokutil exits 0 when no keys are enrolled, and nonzero only when it can't read them
    MOK_ERR=$(cd "$MOK_DIR" && mokutil --export 2>&1 >/dev/null)
    MOK_STATUS=$?
    UNKNOWN_MOKS=()
    for der in "$MOK_DIR"/MOK-*.der; do
        [[ -e $der ]] || continue
        CERT=$(openssl x509 -inform DER -in "$der" -noout -subject -issuer 2>/dev/null)
        grep -Eq "$WELL_KNOWN_KEYS" <<<"$CERT" || UNKNOWN_MOKS+=("$der")
    done
    if (( MOK_STATUS )); then
        fail "Only well-known Machine Owner Keys" "Couldn't read the enrolled keys (mokutil says: ${MOK_ERR//$'\n'/ })"
    elif (( ${#UNKNOWN_MOKS[@]} )); then
        # Never suggest deleting a key that the kernel, an EFI binary or a loaded module depends on
        cert_cn() {
            openssl x509 -inform DER -in "$1" -noout "$2" -nameopt multiline,utf8,-esc_msb 2>/dev/null | sed -n 's/^ *commonName *= *//p' | head -n1
        }
        ESP_DIR=/boot/efi/EFI
        mapfile -t BOOT_FILES < <(find "$ESP_DIR" -type f -iname '*.efi' 2>/dev/null)
        BOOT_READABLE=1
        [[ ${#BOOT_FILES[@]} -gt 0 && -r $KERNEL ]] || BOOT_READABLE=0
        BOOT_FILES+=("$KERNEL")
        declare -A SIGNED_MODULES=()
        while read -r mod _; do
            SIGNER=$(modinfo -F signer "$mod" 2>/dev/null)
            [[ -n $SIGNER ]] && SIGNED_MODULES[$SIGNER]+=" $mod"
        done </proc/modules

        # BOOT and fedora are this system's ESP folders, plus whichever entry the firmware booted, which may chainload them.
        # If that's unknown, treat every folder as ours
        EFI_ENTRIES=$(efibootmgr 2>/dev/null)
        BOOT_CURRENT=$(sed -n 's/^BootCurrent: //p' <<<"$EFI_ENTRIES")
        CURRENT_ENTRY=""
        if [[ -n $BOOT_CURRENT ]]; then
            CURRENT_ENTRY=$(grep -E "^Boot${BOOT_CURRENT}[* ]" <<<"$EFI_ENTRIES" | grep -oiE '\\EFI\\[^\\]+' | head -n1)
            CURRENT_ENTRY=${CURRENT_ENTRY##*\\}
        fi

        KEY_LINES=()
        SAFE_KEYS=""
        SAFE_FILES=()
        OTHER_FILES=()
        for der in "${UNKNOWN_MOKS[@]}"; do
            FILE=${der##*/}
            NAME=$(cert_cn "$der" -subject)
            ISSUER=$(cert_cn "$der" -issuer)
            KEY="'${NAME:-unnamed}' (${FILE})"
            DN=$(openssl x509 -inform DER -in "$der" -noout -subject -nameopt compat 2>/dev/null)
            DN=${DN#subject=}
            if [[ -z $DN ]]; then
                KEY_LINES+=("${KEY}. It couldn't be read, so this system may need it to boot and it cannot be deleted.")
                continue
            fi
            SIGNS_KERNEL=0
            SIGNS_BOOTLOADER=0
            declare -A OTHER_ENTRIES=()
            for file in "${BOOT_FILES[@]}"; do
                # Not sbverify --cert, which accepts any key for binaries that embed a certificate chain, like shim
                sbverify --list "$file" 2>/dev/null | sed -E 's/^ *(- )?((subject|issuer): *)?//' | grep -Fx -- "$DN" >/dev/null || continue
                ENTRY=${file#"$ESP_DIR"/}
                ENTRY=${ENTRY%%/*}
                if [[ $file == "$KERNEL" ]]; then
                    SIGNS_KERNEL=1
                elif [[ -z $CURRENT_ENTRY || ${ENTRY,,} == "${CURRENT_ENTRY,,}" || ${ENTRY,,} =~ ^(boot|fedora)$ ]]; then
                    SIGNS_BOOTLOADER=1
                else
                    OTHER_ENTRIES[$ENTRY]=1
                fi
            done
            # modinfo reports a module's signer by the issuer of its certificate, so check both names
            DRIVERS=""
            [[ -n $NAME ]] && DRIVERS=${SIGNED_MODULES[$NAME]:-}
            [[ -n $ISSUER && $ISSUER != "$NAME" ]] && DRIVERS+=${SIGNED_MODULES[$ISSUER]:-}

            if (( SIGNS_KERNEL || SIGNS_BOOTLOADER )); then
                USES=()
                (( SIGNS_KERNEL )) && USES+=("the running kernel")
                (( SIGNS_BOOTLOADER )) && USES+=("this system's bootloader")
                [[ -n $DRIVERS ]] && USES+=("these drivers:${DRIVERS}")
                SIGNS=${USES[0]}
                (( ${#USES[@]} == 3 )) && SIGNS+=", ${USES[1]}"
                (( ${#USES[@]} > 1 )) && SIGNS+=" and ${USES[-1]}"
                KEY_LINES+=("${KEY}. It signs ${SIGNS}. This system may not boot without it, so it cannot be deleted.")
            elif [[ -n $DRIVERS ]]; then
                KEY_LINES+=("${KEY}. It signs these drivers, which won't load without it, so it cannot be deleted:${DRIVERS}.")
            elif (( ! BOOT_READABLE )); then
                KEY_LINES+=("${KEY}. Couldn't read the kernel and the EFI binaries in /boot/efi, so this system may need it to boot. Check what it signs before deleting it.")
            elif (( ${#OTHER_ENTRIES[@]} )); then
                KEY_LINES+=("${KEY}. It signs the bootloader for another boot entry (${!OTHER_ENTRIES[*]}). This system doesn't need it, but only delete it if you no longer use that entry.")
                OTHER_FILES+=("$FILE")
            else
                SAFE_KEYS+="${SAFE_KEYS:+, }${KEY}"
                SAFE_FILES+=("$FILE")
            fi
        done

        fail "Only well-known Machine Owner Keys"
        for line in "${KEY_LINES[@]}"; do
            printf '       %s\n' "Not well-known: ${line}"
        done
        EXPORT="run 'mokutil --export' in an empty directory"
        if (( ${#SAFE_FILES[@]} )); then
            THESE="These keys are"
            IT=them
            if (( ${#SAFE_FILES[@]} == 1 )); then
                THESE="This key is"
                IT=it
            fi
            printf '       %s\n' "Not well-known: ${SAFE_KEYS}. ${THESE} not used by the running kernel, any boot entry on this drive or any loaded driver, and may be safely deleted."
            printf '       %s\n' "To delete ${IT}, ${EXPORT}, then 'sudo mokutil --delete ${SAFE_FILES[*]}'.${OTHER_FILES[*]:+ Add ${OTHER_FILES[*]} for any boot entry you no longer use.}"
        elif (( ${#OTHER_FILES[@]} == 1 )); then
            printf '       %s\n' "If you no longer use that entry, ${EXPORT}, then 'sudo mokutil --delete ${OTHER_FILES[0]}'."
        elif (( ${#OTHER_FILES[@]} )); then
            printf '       %s\n' "For any of those entries you no longer use, ${EXPORT}, then 'sudo mokutil --delete' with its key: ${OTHER_FILES[*]}."
        fi
        if (( ${#SAFE_FILES[@]} + ${#OTHER_FILES[@]} )); then
            printf '       %s\n' "If asked for a password, use 'universalblue'. At next reboot, select 'Delete MOK' in the mokutil UEFI menu and enter 'universalblue' again."
        fi
    else
        pass "Only well-known Machine Owner Keys"
    fi

    # 2. TPM 2.0
    if [[ $(cat /sys/class/tpm/tpm0/tpm_version_major 2>/dev/null) == 2 ]]; then
        pass "TPM 2.0"
    elif [[ -e /sys/class/tpm/tpm0 ]]; then
        fail "TPM 2.0" "Found a TPM, but it isn't version 2.0"
    else
        fail "TPM 2.0" "No TPM found. Enable it in your BIOS (often called fTPM, PTT or Security Device)"
    fi

    # 3. Measured boot
    EVENT_LOG=/sys/kernel/security/tpm0/binary_bios_measurements
    if [[ ! -e $EVENT_LOG ]]; then
        fail "Measured boot" "No TPM boot measurements found"
    else
        # GRUB measures into PCRs 8 and 9, systemd-boot and systemd-stub into 11 and 12
        if ! PCRS=$(tpm2_eventlog "$EVENT_LOG" 2>/dev/null); then
            TPM_ERR=$(tpm2_eventlog "$EVENT_LOG" 2>&1 >/dev/null)
            # The log's first event lists the PCR banks, and tpm2_eventlog can't replay an SM3_256 one
            read -ra HDR < <(od -An -v -tx1 -w4096 -N4096 "$EVENT_LOG" 2>/dev/null)
            SM3=0
            if [[ ${HDR[*]:32:16} == "53 70 65 63 20 49 44 20 45 76 65 6e 74 30 33 00" ]]; then
                for ((bank = 0; bank < 0x${HDR[56]:-0}; bank++)); do
                    [[ ${HDR[60 + 4 * bank]:-}${HDR[61 + 4 * bank]:-} == 1200 ]] && SM3=1
                done
            fi
            if (( SM3 )); then
                fail "Measured boot" "The SM3_256 PCR bank is enabled, so the boot log can't be read. Disable SM3_256 in your UEFI's TPM settings, then reboot."
            else
                fail "Measured boot" "Couldn't read the TPM boot log (tpm2_eventlog says: ${TPM_ERR//$'\n'/ })"
            fi
        elif grep -Eq '^\s*PCRIndex: (8|9|11|12)$' <<<"$PCRS"; then
            pass "Measured boot" "The boot manager recorded its measurements"
        else
            fail "Measured boot" "The firmware measured the boot, but the boot manager didn't"
        fi
    fi

    # 4. Signed kernel & kernel modules
    if [[ ! -r $KERNEL ]]; then
        fail "Signed kernel" "Couldn't find the running kernel at $KERNEL"
    # sbverify exits 0 for an unsigned kernel too, and nonzero only when it can't read the file
    elif ! SIGNERS=$(sbverify --list "$KERNEL" 2>&1); then
        fail "Signed kernel" "Couldn't read the kernel's signatures (sbverify says: ${SIGNERS//$'\n'/ })"
    else
        SIGNER_CN=$(sed -n 's|^ *- subject: .*/CN=\([^/]*\).*|\1|p' <<<"$SIGNERS" | head -n1)
        if ! grep -q 'subject:' <<<"$SIGNERS"; then
            fail "Signed kernel" "Kernel $(uname -r) is not signed"
        elif WELL_KNOWN_LINE=$(grep -Em1 "$WELL_KNOWN_KEYS" <<<"$SIGNERS"); then
            # A kernel can have several signatures, so name the well-known one
            SIGNER_CN=$(sed -n 's|.*/CN=\([^/]*\).*|\1|p' <<<"$WELL_KNOWN_LINE")
            pass "Signed kernel" "Kernel $(uname -r) is signed by '${SIGNER_CN:-unnamed}'"
        else
            fail "Signed kernel" "Kernel $(uname -r) is signed by '${SIGNER_CN:-unnamed}', which is not a well-known key"
        fi
    fi

    UNSIGNED=()
    MODULES=0
    while read -r mod _; do
        MODULES=$((MODULES + 1))
        [[ $(cat "/sys/module/$mod/taint" 2>/dev/null) == *E* ]] && UNSIGNED+=("$mod")
    done </proc/modules
    # FedoraPI's signed akmods drivers are signed with a key that's only trusted once Secure Boot is set up, so that's the fix
    if (( ! SECURE_BOOT )); then
        skip "Signed kernel modules" "FedoraPI's signed akmods drivers are only trusted with Secure Boot on. See the guide above."
    elif (( ${#UNSIGNED[@]} )); then
        fail "Signed kernel modules" "Unsigned modules loaded: ${UNSIGNED[*]}"
    elif [[ -z $TAINTED ]]; then
        fail "Signed kernel modules" "Couldn't read the kernel's taint flags from /proc/sys/kernel/tainted"
    elif (( TAINTED & 8192 )); then
        fail "Signed kernel modules" "An unsigned module was loaded during this boot (reboot to clear)"
    else
        pass "Signed kernel modules" "All ${MODULES} loaded modules are signed"
    fi

    # 5. IOMMU enabled, with passthrough disabled (not required on handhelds).
    # EAC wants both kargs on the command line, on AMD too, not just a kernel default.
    # The hints only say what's missing, since --set-kargs sets them
    PASSTHROUGH=()
    for arg in iommu=pt iommu.passthrough=1 amd_iommu=pt; do
        has_karg "$arg" && PASSTHROUGH+=("$arg")
    done
    IOMMU_OFF_NOW=()
    for arg in "${IOMMU_OFF_KARGS[@]}"; do
        has_karg "$arg" && IOMMU_OFF_NOW+=("$arg")
    done
    IOMMU_MISSING=0
    for arg in iommu.passthrough=0 intel_iommu=on; do
        has_karg "$arg" || IOMMU_MISSING=1
    done
    DEFAULT_PASSTHROUGH=0
    if ! has_karg iommu.passthrough=0 &&
        grep -q '^CONFIG_IOMMU_DEFAULT_PASSTHROUGH=y' "/usr/lib/modules/$(uname -r)/config" 2>/dev/null; then
        DEFAULT_PASSTHROUGH=1
    fi
    IOMMU_DEVICE=0
    compgen -G '/sys/class/iommu/*' >/dev/null && IOMMU_DEVICE=1
    if (( RYZENADJ_HANDHELD )); then
        # The IOMMU kargs aren't needed on handhelds, so only mention it when the IOMMU is off or in passthrough
        if (( ! IOMMU_DEVICE || ${#PASSTHROUGH[@]} || ${#IOMMU_OFF_NOW[@]} || DEFAULT_PASSTHROUGH )); then
            pass "IOMMU enabled, passthrough disabled" "Not required on handheld devices"
        else
            pass "IOMMU enabled, passthrough disabled"
        fi
    elif (( ${#IOMMU_OFF_NOW[@]} )); then
        # --set-kargs never removes these, so this is the one hint that still gives a command
        fail "IOMMU enabled, passthrough disabled" "The IOMMU is turned off with ${IOMMU_OFF_NOW[*]}, which is usually there because this hardware has trouble with it on. If you're sure it's safe, run 'grubby --update-kernel=ALL --remove-args=$(IFS=' '; echo "${IOMMU_OFF_NOW[*]}")', reboot, then run 'ujust check-anticheat --set-kargs' again."
    elif (( ! IOMMU_DEVICE )) && grep -q GenuineIntel /proc/cpuinfo; then
        fail "IOMMU enabled, passthrough disabled" "Enable VT-d in your BIOS"
    elif (( ! IOMMU_DEVICE )); then
        fail "IOMMU enabled, passthrough disabled" "Enable IOMMU (AMD-Vi) in your BIOS"
    elif (( ! ${#PASSTHROUGH[@]} && ! IOMMU_MISSING )); then
        pass "IOMMU enabled, passthrough disabled"
    elif (( ${#PASSTHROUGH[@]} )); then
        fail "IOMMU enabled, passthrough disabled" "Passthrough is on (${PASSTHROUGH[*]})"
    elif (( DEFAULT_PASSTHROUGH )); then
        fail "IOMMU enabled, passthrough disabled" "Passthrough is on by default in this kernel"
    else
        fail "IOMMU enabled, passthrough disabled" "EAC needs iommu.passthrough=0 and intel_iommu=on on the kernel command line"
    fi

    # 6. Kernel lockdown in exactly integrity mode, requested on the command line
    LOCKDOWN=$(sed -n 's/.*\[\(.*\)\].*/\1/p' /sys/kernel/security/lockdown 2>/dev/null)
    # With Secure Boot off the kernel ignores enrolled MOKs, and lockdown refuses modules it can't verify,
    # so FedoraPI's signed akmods drivers (NVIDIA's included) would stop loading
    LOCKDOWN_NOTE=""
    (( SECURE_BOOT )) || LOCKDOWN_NOTE=" Set up Secure Boot first. With Secure Boot off, lockdown stops FedoraPI's signed akmods drivers, like NVIDIA's, from loading."
    # Some handhelds require RyzenAdj for TDP control, so never point them at lockdown
    (( RYZENADJ_HANDHELD )) && LOCKDOWN_NOTE=""
    if [[ $LOCKDOWN == integrity ]] && has_karg lockdown=integrity; then
        pass "Kernel lockdown integrity mode" "Lockdown mode is 'integrity'"
    elif [[ $LOCKDOWN == integrity ]]; then
        fail "Kernel lockdown integrity mode" "Lockdown mode is 'integrity', but EAC needs it set on the kernel command line."
    elif [[ $LOCKDOWN == confidentiality ]]; then
        fail "Kernel lockdown integrity mode" "Lockdown mode is 'confidentiality', but EAC needs exactly 'integrity'.${LOCKDOWN_NOTE}"
    elif (( RYZENADJ_HANDHELD )); then
        fail "Kernel lockdown integrity mode" "Lockdown mode is '${LOCKDOWN:-unavailable}'."
        printf '       %s\n' "${bold}Note:${normal} Handhelds that need RyzenAdj for TDP control should hold off on enabling kernel lockdown for now. We're working on a solution."
    else
        fail "Kernel lockdown integrity mode" "Lockdown mode is '${LOCKDOWN:-unavailable}'. EAC needs lockdown=integrity on the kernel command line.${LOCKDOWN_NOTE}"
    fi

    # 7. Kexec disabled, requested on the command line. EAC fails if the kernel has no kexec sysctl
    KEXEC=$(cat /proc/sys/kernel/kexec_load_disabled 2>/dev/null)
    if [[ -z $KEXEC ]]; then
        fail "Kexec disabled" "This kernel has no kexec_load_disabled sysctl, which EAC needs to read"
    elif [[ $KEXEC == 1 ]] && has_karg sysctl.kernel.kexec_load_disabled=1; then
        pass "Kexec disabled"
    elif [[ $KEXEC == 1 ]]; then
        fail "Kexec disabled" "Kexec is disabled, but EAC needs it disabled on the kernel command line"
    else
        fail "Kexec disabled" "Kexec is enabled. EAC needs sysctl.kernel.kexec_load_disabled=1 on the kernel command line"
    fi

    # 8. BPF LSM active
    LSMS=$(cat /sys/kernel/security/lsm 2>/dev/null)
    if [[ ,$LSMS, == *,bpf,* ]]; then
        pass "BPF LSM active"
    elif [[ -z $LSMS ]]; then
        fail "BPF LSM active" "Couldn't read the active LSMs from /sys/kernel/security/lsm"
    else
        # lsm= replaces the kernel's whole default list, so only suggest adding bpf to one that's already there
        LSM_ARGS=()
        for arg in "${CMDLINE[@]}"; do
            [[ $arg == lsm=* ]] && LSM_ARGS+=("$arg")
        done
        if (( ${#LSM_ARGS[@]} )); then
            fail "BPF LSM active" "Active LSMs: ${LSMS}. The lsm= kernel argument leaves out bpf"
        else
            fail "BPF LSM active" "Active LSMs: ${LSMS}. This kernel leaves bpf out of its default LSMs. Adding an lsm= kernel argument would replace that whole list, so this needs a kernel fix."
        fi
    fi

    echo
    if (( FAILED )); then
        echo "${red}${bold}${FAILED} of $((PASSED + FAILED + SKIPPED)) checks failed.${normal} Fix the items above, then reboot and run this again."
        echo "Kernel argument changes take effect after a reboot."
    else
        echo "${green}${bold}All $((PASSED + FAILED + SKIPPED)) checks passed.${normal} This system meets the EAC Linux v2 requirements."
    fi

    [[ -n $ACTION ]] && kargs_action
    # Point at --set-kargs when it has something to set and can run here
    if [[ -z $(set_kargs_blocker) ]] && plan_kargs --set-kargs && (( ! ${#IOMMU_OFF[@]} )); then
        if (( ${#KARGS_FIX[@]} )); then
            echo
            echo "To set the kernel arguments EAC needs, run ${cyan}${bold}ujust check-anticheat --set-kargs${normal}"
        elif (( REBOOT_PENDING )); then
            echo
            echo "EAC's kernel arguments are set for the next boot. Reboot to apply them."
        fi
    fi


# --- Receitas do Bazzite (desktop/shared) portadas, sem duplicar as do Bluefin ---

# Show the testing (pre-release) changelog
[group("system")]
changelogs-testing:
    #!/usr/bin/bash
    CONTENT=$(curl -s https://api.github.com/repos/ublue-os/bazzite/releases | jq -r 'map(select(.prerelease)) | .[0].body')
       echo "$CONTENT" | glow -

# Disable NTFS/exFAT monitor and notification service
_disable-ntfs-service:
    #!/usr/bin/bash
    systemctl disable --now --user ntfs-nag.service
    systemctl mask --now --user ntfs-nag.service

# Install System Flatpaks (Support for Rebasing)
_install-system-flatpaks:
    #!/usr/bin/bash
    IMAGE_INFO="/usr/share/ublue-os/image-info.json"
    BASE_IMAGE_NAME=$(jq -r '."base-image-name"' < $IMAGE_INFO)
    if [[ ${BASE_IMAGE_NAME} == 'silverblue' ]]; then
        FLATPAKS="gnome_flatpaks/flatpaks"
    else
        FLATPAKS="kde_flatpaks/flatpaks"
    fi
    FLATPAK_LIST="$(curl https://raw.githubusercontent.com/ublue-os/bazzite/main/installer/${FLATPAKS} | tr '\n' ' ')"
    flatpak --system -y install --reinstall --or-update ${FLATPAK_LIST}

# Manage SSH availability. Options: status | enable | disable | start
[group("network")]
ssh ACTION="":
    #!/usr/bin/bash
    source /usr/lib/ujust/ujust.sh
    SSH_STATE="$(systemctl is-enabled sshd 2>/dev/null || true)"
    get_status_token() {
      if [[ -z "$SSH_STATE" ]]; then
        return 1
      elif [[ "$SSH_STATE" == *enabled* ]]; then
        echo "enable"
      elif systemctl is-active --quiet sshd; then
        echo "start"
      else
        echo "disable"
      fi
    }
    OPTION="{{ ACTION }}"
    if [ "$OPTION" == "status" ]; then
      get_status_token
      exit $?
    fi
    # Get hostname and IP address
    HOSTNAME=$(hostname)
    IP_ADDRESS=$(hostname -I | awk '{print $1}') # First IP address
    # Get current SSH status
    SSH_STATUS="Disabled"
    if [[ "$(get_status_token)" == "enable" ]]; then
      SSH_STATUS="Enabled"
    fi
    if [ "$OPTION" == "help" ]; then
      echo "Usage: ujust ssh <option>"
      echo "  <option>: Specify the option to skip the interactive prompt"
      echo "  Use 'enable' to enable SSH on boot"
      echo "  Use 'disable' to disable SSH on boot"
      echo "  Use 'start' to start SSH for this boot only, disabling SSH on boot"
      exit 0
    elif [ "$OPTION" == "" ]; then
      # Display current status
      echo -e "\n${bold}Hostname:${normal} $HOSTNAME"
      echo -e "${bold}IP Address:${normal} $IP_ADDRESS"
      if [ "$SSH_STATUS" == "Enabled" ]; then
        echo -e "${bold}SSH Availability on Boot:${normal} ${green}$SSH_STATUS${normal}\n"
      else
        echo -e "${bold}SSH Availability on Boot:${normal} ${yellow}$SSH_STATUS${normal}\n"
      fi
      # Prompt user for action
      echo "Choose an option:"
      OPTION=$(ugum choose "Enable SSH" "Disable SSH" "Start until restart" "Exit without saving")
    fi
    case "$OPTION" in
      "Enable SSH"|enable)
        echo "Enabling SSH on boot..."
        sudo systemctl enable --now sshd
        echo -e "SSH is now ${green}Enabled${normal}. You can SSH using:"
        echo -e "${bold}${USER}@${IP_ADDRESS}${normal}"
        echo " "
        ;;
      "Disable SSH"|disable)
        echo "Disabling SSH on boot..."
        sudo systemctl disable --now sshd
        echo -e "SSH is now ${yellow}Disabled${normal}."
        echo " "
        ;;
      "Start until restart"|start)
        echo "Starting SSH for this boot only..."
        sudo systemctl disable sshd || exit $?
        sudo systemctl start sshd || exit $?
        echo -e "SSH is now ${green}Running${normal} until restart. You can SSH using:"
        echo -e "${bold}${USER}@${IP_ADDRESS}${normal}"
        echo " "
        ;;
      "Exit without saving"|*)
        echo "No changes made."
        ;;
    esac

# Manage REISUB, useful for force rebooting systems when pageflip timeouts and/or other horrible things happen. Options: status | enable | disable
[group("system")]
reisub ACTION="":
    #!/usr/bin/bash
    set -euo pipefail
    source /usr/lib/ujust/ujust.sh
    FILE="/etc/sysctl.d/90-sysrq.conf"
    get_status_token() {
      if [[ -f "$FILE" ]]; then
        echo "enable"
      else
        echo "disable"
      fi
    }
    CURRENT="Disabled"
    if [[ "$(get_status_token)" == "enable" ]]; then
      CURRENT="Enabled"
    fi
    OPTION="{{ ACTION }}"
    if [[ "$OPTION" == "status" ]]; then
      get_status_token
      exit 0
    fi
    if [[ -z "$OPTION" ]]; then
      echo -e "${bold}REISUB keys:${normal} $CURRENT"
      echo ""
      OPTION="$(ugum choose "Enable" "Disable" "Exit without saving")"
    fi
    case "$OPTION" in
      Enable|enable)
        echo "kernel.sysrq = 1" | sudo tee "$FILE" > /dev/null
        sudo systemctl restart systemd-sysctl.service
        echo -e "${bold}${green}Enabled${normal}: kernel.sysrq=1"
        ;;
      Disable|disable)
        sudo rm -f "$FILE"
        sudo systemctl restart systemd-sysctl.service
        echo -e "${red}${bold}Disabled${normal}: kernel.sysrq=1 removed"
        ;;
      *)
        echo "${blue}No changes made.${normal}"
        ;;
    esac

# Regenerate GRUB config, useful in dual-boot scenarios where a second operating system isn't listed
[group("system")]
regenerate-grub:
    #!/usr/bin/bash
    source /usr/libexec/bazzite-boot-remount
    remount_boot_rw
    if [ -d /sys/firmware/efi ]; then
      sudo grub2-mkconfig -o /etc/grub2-efi.cfg
    else
      sudo grub2-mkconfig -o /etc/grub2.cfg
    fi
    remount_boot_ro

# Set GRUB menu timeout and regenerate config. Options: no-timeout | instant | 1-second | 3-seconds | 5-seconds | 10-seconds | custom
[group("system")]
grub-timeout ACTION="":
    #!/usr/bin/bash
    set -euo pipefail
    source /usr/libexec/bazzite-boot-remount
    source /usr/lib/ujust/ujust.sh

    GRUB_FILE="/etc/default/grub"
    GRUB_FILE_EXISTED="false"
    GRUB_FILE_BACKUP=""
    BOOT_REMOUNTED="false"

    print_help() {
      echo "Usage: ujust grub-timeout <option>"
      echo "  <option>: Specify the timeout to skip the interactive prompt"
      echo "  Use 'no-timeout' or '-1' to keep the GRUB menu open until the user makes a choice"
      echo "  Use 'instant' or '0' to skip the GRUB menu. Menu appears with Shift being held."
      echo "  Use '1-second', '3-seconds', '5-seconds', or '10-seconds' for common timeouts"
      echo "  Use 'custom' to enter a custom whole number from 0 to 60 seconds"
    }

    confirm_existing_grub_file() {
      local CONFIRM_CHOICE
      clear
      echo "${bold}Existing GRUB File${normal}"
      echo "$GRUB_FILE already exists."
      echo "Only GRUB_TIMEOUT will be changed temporarily."
      echo "The GRUB config will be regenerated, then the original file will be restored."
      echo "The existing file will not be deleted."
      echo ""
      CONFIRM_CHOICE=$(ugum choose "Continue" "Exit without changes")
      if [[ "$CONFIRM_CHOICE" != "Continue" ]]; then
        echo "No changes made."
        exit 0
      fi
    }

    cleanup() {
      local EXIT_CODE=$?
      if [[ "$GRUB_FILE_EXISTED" == "true" && -n "$GRUB_FILE_BACKUP" && -f "$GRUB_FILE_BACKUP" ]]; then
        echo "Restoring previous $GRUB_FILE..."
        sudo cp -a "$GRUB_FILE_BACKUP" "$GRUB_FILE" || true
        sudo rm -f "$GRUB_FILE_BACKUP"
      else
        echo "Removing temporary $GRUB_FILE..."
        sudo rm -f "$GRUB_FILE" || true
      fi

      if [[ "$BOOT_REMOUNTED" == "true" ]]; then
        remount_boot_ro || true
      fi

      exit "$EXIT_CODE"
    }

    validate_timeout() {
      local TIMEOUT="$1"
      if [[ "$TIMEOUT" =~ ^[0-9]+$ ]] && (( TIMEOUT <= 60 )); then
        return 0
      fi

      return 1
    }

    prompt_custom_timeout() {
      local CUSTOM_TIMEOUT
      while true; do
        read -r -p "Enter GRUB timeout in seconds (0-60): " CUSTOM_TIMEOUT || exit 1
        if validate_timeout "$CUSTOM_TIMEOUT" >/dev/null; then
          TIMEOUT="$CUSTOM_TIMEOUT"
          return 0
        fi

        echo "Please enter a whole number from 0 to 60 seconds." >&2
      done
    }

    set_timeout_from_option() {
      local OPTION_LOWER
      OPTION_LOWER="$(echo "$1" | tr '[:upper:]' '[:lower:]')"

      case "$OPTION_LOWER" in
        "no timeout (-1)"|no-timeout|never|-1)
          TIMEOUT="-1"
          ;;
        "skip menu (0 seconds - menu appears with shift being held)"|instant|0)
          TIMEOUT="0"
          ;;
        "1 second"|1-second|1-seconds|1)
          TIMEOUT="1"
          ;;
        "3 seconds"|3-seconds|3-second|3)
          TIMEOUT="3"
          ;;
        "5 seconds"|5-seconds|5-second|5)
          TIMEOUT="5"
          ;;
        "10 seconds"|10-seconds|10-second|10)
          TIMEOUT="10"
          ;;
        "custom timeout"|custom)
          prompt_custom_timeout
          ;;
        help)
          print_help
          exit 0
          ;;
        "exit without changes"|exit)
          exit 0
          ;;
        *)
          if [[ "$OPTION_LOWER" == "-1" ]]; then
            TIMEOUT="-1"
          elif validate_timeout "$OPTION_LOWER" >/dev/null; then
            TIMEOUT="$OPTION_LOWER"
          else
            echo "Invalid timeout option: $1" >&2
            print_help
            exit 1
          fi
          ;;
      esac
    }

    OPTION="{{ ACTION }}"
    if [[ -z "$OPTION" ]]; then
      echo "${bold}GRUB Timeout${normal}"
      echo "Choose how long GRUB should wait before booting the default entry."
      echo "This will regenerate the GRUB config."
      OPTION=$(ugum choose "No Timeout (-1)" "Skip Menu (0 seconds - Menu appears with Shift being held)" "1 Second" "3 Seconds" "5 Seconds" "10 Seconds" "Custom Timeout" "Exit without changes")
    fi

    TIMEOUT=""
    set_timeout_from_option "$OPTION"

    if [[ -e "$GRUB_FILE" ]]; then
      confirm_existing_grub_file
    fi

    trap cleanup EXIT

    if sudo test -e "$GRUB_FILE"; then
      GRUB_FILE_EXISTED="true"
      GRUB_FILE_BACKUP="$(mktemp)"
      sudo cp -a "$GRUB_FILE" "$GRUB_FILE_BACKUP"
    fi

    remount_boot_rw
    BOOT_REMOUNTED="true"

    echo "Writing temporary GRUB_TIMEOUT=$TIMEOUT to $GRUB_FILE..."
    if sudo test -e "$GRUB_FILE" && sudo grep -q '^GRUB_TIMEOUT=' "$GRUB_FILE"; then
      sudo sed -i "s/^GRUB_TIMEOUT=.*/GRUB_TIMEOUT=$TIMEOUT/" "$GRUB_FILE"
    else
      printf 'GRUB_TIMEOUT=%s\n' "$TIMEOUT" | sudo tee -a "$GRUB_FILE"
    fi

    echo "Regenerating GRUB config..."
    if [ -d /sys/firmware/efi ]; then
      sudo grub2-mkconfig -o /etc/grub2-efi.cfg
    else
      sudo grub2-mkconfig -o /etc/grub2.cfg
    fi

    case "$TIMEOUT" in
      -1)
        echo "GRUB timeout has been set to wait until the user makes a choice in the generated config."
        ;;
      0)
        echo "GRUB timeout has been set to skip the menu. Menu appears with Shift being held."
        ;;
      *)
        echo "GRUB timeout has been set to $TIMEOUT seconds in the generated config."
        ;;
    esac

# Configure grub bootmenu visibility. Pass action 'help' for more info. Options: hide | unhide | show. Pairing: hide = Hide After Successful Boot | unhide = Same except when Dual Booting | show = Always Show Grub
[group("system")]
configure-grub ACTION="":
    #!/usr/bin/bash
    source /usr/libexec/bazzite-boot-remount
    source /usr/lib/ujust/ujust.sh
    # Function to display usage/help with some color
    print_help() {
      echo -e "Usage: ujust configure-grub <option>"
      echo
      echo -e "Where <option> can be:"
      echo -e "  ${bold}${cyan}hide${normal} = GRUB is hidden after a successful boot, even for dual-boot setups."
      echo -e "  ${bold}${yellow}unhide${normal} = GRUB is hidden after a successful boot, but it will show if dual-booting."
      echo -e "  ${bold}${green}show${normal} = GRUB always shows on boot."
      echo
      echo "If <option> is omitted, you will be prompted to choose interactively."
    }
    # Function to get the current GRUB menu_auto_hide setting and explain it
    get_current_setting() {
      local CURRENT_SETTING
      if sudo grub2-editenv - list | grep -q '^menu_auto_hide='; then
        CURRENT_SETTING=$(sudo grub2-editenv - list | awk -F= '/menu_auto_hide/ {print $2}')
      else
        CURRENT_SETTING=""
      fi
      if [ -z "$CURRENT_SETTING" ]; then
        echo "Current GRUB menu_auto_hide setting: ${bold}${red}Not Set (default to 0)${normal}"
        echo "Explanation:"
        echo "  - ${bold}0${normal}: GRUB always shows on boot."
        return 0
      else
        case "$CURRENT_SETTING" in
          0)
            echo "Current GRUB menu_auto_hide setting: ${bold}${green}0 (Always Show)${normal}"
            echo "Explanation:"
            echo "  - ${bold}0${normal}: GRUB always shows on boot."
            ;;
          1)
            echo "Current GRUB menu_auto_hide setting: ${bold}${yellow}1 (Hide After Successful Boot, except when Dual Booting)${normal}"
            echo "Explanation:"
            echo "  - ${bold}1${normal}: GRUB is hidden after a successful boot, but it will show if dual-booting."
            ;;
          2)
            echo "Current GRUB menu_auto_hide setting: ${bold}${cyan}2 (Hide After Successful Boot)${normal}"
            echo "Explanation:"
            echo "  - ${bold}2${normal}: GRUB is hidden after a successful boot, even for dual-boot setups."
            ;;
          *)
            echo "Current GRUB menu_auto_hide setting: ${bold}${red}Unknown${normal}"
            echo "Explanation:"
            echo "  - This setting is unrecognized. Reset it to 0, 1, or 2."
            ;;
        esac
      fi
    }
    # Interactive menu for choosing the new behavior
    interactive_menu() {
      local options=(
        "Hide After Successful Boot (menu_auto_hide=2)"
        "Same except when Dual Booting (menu_auto_hide=1)"
        "Always Show Grub (unset menu_auto_hide)"
        "Exit without changes"
      )
      local choice
      choice=$(ugum choose "${options[@]}")
      echo "$choice"
    }
    # Function to apply the selected setting
    apply_setting() {
      local selected_option="$1"
      remount_boot_rw
      # Support the interactive strings as well as short commands
      case "$(echo "$selected_option" | tr '[:upper:]' '[:lower:]')" in
        *"(menu_auto_hide=2)"*|hide)
          sudo grub2-editenv - set menu_auto_hide=2
          echo "GRUB menu is now set to ${bold}${cyan}Hide After Successful Boot${normal}."
          ;;
        *"(menu_auto_hide=1)"*|unhide)
          sudo grub2-editenv - set menu_auto_hide=1
          echo "GRUB menu is now set to ${bold}${yellow}Hide After Successful Boot except when Dual Booting${normal}."
          ;;
        *"(unset menu_auto_hide)"*|show)
          sudo grub2-editenv - unset menu_auto_hide
          echo "GRUB menu is now set to ${bold}${green}Always Show${normal}."
          ;;
        *"exit without changes"*|exit)
          echo "${bold}No changes were made. Exiting...${normal}"
          ;;
        help)
          print_help
          ;;
        *)
          echo "${bold}${red}Invalid option selected. No changes were made.${normal}"
          ;;
      esac
      remount_boot_ro
    }
    OPTION="{{ ACTION }}"   # from “configure-grub ACTION=...”
    if [ "$OPTION" == "help" ]; then
      print_help
      exit 0
    fi
    get_current_setting
    echo
    # If no ACTION was passed, go interactive
    if [ -z "$OPTION" ]; then
      NEW_SETTING=$(interactive_menu)
      if [ -n "$NEW_SETTING" ]; then
        apply_setting "$NEW_SETTING"
      else
        echo "${bold}No changes were made.${normal}"
      fi
    else
      apply_setting "$OPTION"
    fi

# Toggle a ramoops config to save panic messages across crashes
[group("system")]
toggle-save-panics ACTION="":
    #!/usr/bin/bash
    source /usr/lib/ujust/ujust.sh

    if [[ -e /etc/modules-load.d/ramoops.conf ]]; then
        STATUS=Enabled
    else
        STATUS=Disabled
    fi

    OPTION="{{ ACTION }}"
    if [ "$OPTION" == "help" ]; then
      echo "Usage: ujust toggle-save-panics <option>"
      echo "  <option>: Specify the option to skip the interactive prompt"
      echo "  Use 'status' to print the current portal status"
      echo "  Use 'enable' to enable ramoops"
      echo "  Use 'disable' to disable ramoops"
      exit 0
    elif [ "$OPTION" == "status" ]; then
      if [ "$STATUS" == "Enabled" ]; then
        echo "enable"
      else
        echo "disable"
      fi
      exit 0
    elif [ "$OPTION" == "" ]; then
      echo Ramoops is a kernel module that will save panic information across a reboot and allow it to be
      echo recovered for debugging.  Panic messages will be written to /var/lib/systemd/pstore.
      echo
      if [ "$STATUS" == "Enabled" ]; then
        echo -e "${bold}ramoops configuration:${normal} ${green}$STATUS${normal}\n"
      else
        echo -e "${bold}ramoops configuration:${normal} ${yellow}$STATUS${normal}\n"
      fi

      OPTION=$(ugum choose "Enable ramoops" "Disable ramoops" "Exit without saving")
    fi

    case "$OPTION" in
      "Enable ramoops"|enable)
        echo "Enabling ramoops..."
        echo
        echo "kernel.panic = 5" | sudo tee /etc/sysctl.d/99-panic.conf > /dev/null
        echo "options ramoops mem_name=ramoops mem_size=0x10000 record_size=0x4000" | \
          sudo tee /etc/modprobe.d/ramoops.conf > /dev/null
        echo "ramoops" | sudo tee /etc/modules-load.d/ramoops.conf > /dev/null
        sudo rpm-ostree kargs \
          --append-if-missing="reserve_mem=64K:4096:ramoops" \
          --append-if-missing="pstore.backend=ramoops"
        ;;
      "Disable ramoops"|disable)
        echo "Disabling ramoops..."
        echo
        sudo rm -f /etc/sysctl.d/99-panic.conf
        sudo rm -f /etc/modprobe.d/ramoops.conf
        sudo rm -f /etc/modules-load.d/ramoops.conf
        sudo rpm-ostree kargs \
          --delete-if-present="reserve_mem=64K:4096:ramoops" \
          --delete-if-present="pstore.backend=ramoops"
        ;;
      "Exit without saving"|*)
        echo "No changes made."
        ;;
    esac

# Add user to "input" group required by certain controller drivers. Options: status | add | remove
[group("hardware")]
add-user-to-input-group ACTION="":
    #!/usr/bin/bash
    get_status_token() {
      if id -nG "$USER" | tr ' ' '\n' | grep -qx "input"; then
        echo "add"
      else
        echo "remove"
      fi
    }
    get_current_status() {
      if [[ "$(get_status_token)" == "add" ]]; then
        echo "Added"
      else
        echo "Not Added"
      fi
    }
    add_user_to_input_group() {
      if ! grep -q "input" /etc/group; then
        sudo bash -c 'grep "input" /lib/group >> /etc/group'
      fi
      sudo usermod -a -G input "$USER"
    }
    remove_user_from_input_group() {
      if grep -q "input" /etc/group; then
        sudo gpasswd -d "$USER" input 2>/dev/null || true
      fi
    }
    OPTION="{{ ACTION }}"
    if [[ "$OPTION" == "help" ]]; then
      echo "Usage: ujust add-user-to-input-group <option>"
      echo "  <option>: Specify the quick option to skip the prompt"
      echo "  Use 'status' to print the current portal token"
      echo "  Use 'add' to add the current user to the input group"
      echo "  Use 'remove' to remove the current user from the input group"
      exit 0
    elif [[ "$OPTION" == "status" ]]; then
      get_status_token
      exit $?
    elif [[ -z "$OPTION" ]]; then
      echo "Current status: $(get_current_status)"
      OPTION=$(ugum choose "Add" "Remove" "Exit without changes")
      case "$OPTION" in
        "Add")
          add_user_to_input_group
          ;;
        "Remove")
          remove_user_from_input_group
          ;;
        *)
          echo "No changes made."
          ;;
      esac
      exit 0
    elif [[ "$OPTION" == "remove" ]]; then
      remove_user_from_input_group
      exit 0
    fi
    add_user_to_input_group

# Manage automounting of labeled BTRFS/EXT4 partitions under /run/media/system. Options: status | enable | disable
[group("automounting")]
automounting ACTION="":
    #!/usr/bin/bash
    source /usr/lib/ujust/ujust.sh
    get_status_token() {
      if [[ -L /etc/systemd/system/multi-user.target.wants/ublue-os-media-automount.service ]]; then
        echo "enable"
      else
        echo "disable"
      fi
    }
    get_current_status() {
      if [[ "$(get_status_token)" == "enable" ]]; then
        echo "Enabled"
      else
        echo "Disabled"
      fi
    }
    enable_automounting() {
      pkexec /usr/bin/bash -lc '
        set -eo pipefail
        rm -f /etc/udev/rules.d/99-media-automount.rules
        if systemctl cat ublue-os-media-automount.service >/dev/null 2>&1; then
          systemctl enable --now ublue-os-media-automount.service
        fi
      '
    }
    disable_automounting_action() {
      pkexec /usr/bin/bash -lc '
        set -eo pipefail
        rm -f /etc/udev/rules.d/99-media-automount.rules
        if systemctl cat ublue-os-media-automount.service >/dev/null 2>&1; then
          systemctl disable ublue-os-media-automount.service
        fi
      '
    }
    OPTION="{{ ACTION }}"
    if [[ "$OPTION" == "help" ]]; then
      echo "Usage: ujust automounting <option>"
      echo "  <option>: Specify the quick option to skip the prompt"
      echo "  Use 'status' to print the current portal token"
      echo "  Use 'enable' to enable automounting"
      echo "  Use 'disable' to disable automounting"
      exit 0
    elif [[ "$OPTION" == "status" ]]; then
      get_status_token
      exit $?
    elif [[ -z "$OPTION" ]]; then
      echo "Current status: $(get_current_status)"
      OPTION=$(ugum choose "Enable" "Disable" "Exit without changes")
      case "$OPTION" in
        "Enable")
          enable_automounting
          ;;
        "Disable")
          disable_automounting_action
          ;;
        *)
          echo "No changes made."
          ;;
      esac
      exit 0
    elif [[ "$OPTION" == "disable" ]]; then
      disable_automounting_action
      exit 0
    fi
    enable_automounting

# Enable framework automounting udev rules.
[group("automounting")]
enable-framework-automount:
    #!/usr/bin/pkexec /usr/bin/bash
    set -eo pipefail
    rm -f /etc/udev/rules.d/99-framework-steam-automount.rules

# Disable framework automounting udev rules.
[group("automounting")]
disable-framework-automount:
    #!/usr/bin/pkexec /usr/bin/bash
    set -eo pipefail
    ln -sf /dev/null /etc/udev/rules.d/99-framework-steam-automount.rules

# Manage SteamOS automount. Options: status | enable | disable
[group("automounting")]
steamos-automount ACTION="":
    #!/usr/bin/bash
    source /usr/lib/ujust/ujust.sh
    RULE_FILE="/etc/udev/rules.d/99-steamos-automount.rules"
    get_status_token() {
      if [[ -L "$RULE_FILE" ]] && [[ "$(readlink "$RULE_FILE")" == "/dev/null" ]]; then
        echo "disable"
      else
        echo "enable"
      fi
    }
    get_current_status() {
      if [[ "$(get_status_token)" == "enable" ]]; then
        echo "Enabled"
      else
        echo "Disabled"
      fi
    }
    enable_steamos_automount() {
      pkexec rm -f "$RULE_FILE"
    }
    disable_steamos_automount_action() {
      pkexec ln -sf /dev/null "$RULE_FILE"
    }
    OPTION="{{ ACTION }}"
    if [[ "$OPTION" == "help" ]]; then
      echo "Usage: ujust steamos-automount <option>"
      echo "  <option>: Specify the quick option to skip the prompt"
      echo "  Use 'status' to print the current portal token"
      echo "  Use 'enable' to enable SteamOS automount"
      echo "  Use 'disable' to disable SteamOS automount"
      exit 0
    elif [[ "$OPTION" == "status" ]]; then
      get_status_token
      exit $?
    elif [[ -z "$OPTION" ]]; then
      echo "Current status: $(get_current_status)"
      OPTION=$(ugum choose "Enable" "Disable" "Exit without changes")
      case "$OPTION" in
        "Enable")
          enable_steamos_automount
          ;;
        "Disable")
          disable_steamos_automount_action
          ;;
        *)
          echo "No changes made."
          ;;
      esac
      exit 0
    elif [[ "$OPTION" == "disable" ]]; then
      disable_steamos_automount_action
      exit 0
    fi
    enable_steamos_automount

# Disable all partition automounting. This might increase boot times.
[group("automounting")]
disable-automount-all:
    @pkexec --keep-cwd ujust disable-framework-automount automounting disable steamos-automount disable

# Enable all automounting.
[group("automounting")]
enable-automount-all:
    @pkexec --keep-cwd ujust enable-framework-automount automounting enable steamos-automount enable

# Enable support for Tailscale. Options: status | enable | disable
[group("network")]
tailscale ACTION="":
    #!/usr/bin/bash
    source /usr/lib/ujust/ujust.sh
    TAILSCALE_STATE="$(systemctl is-enabled tailscaled.service 2>/dev/null || true)"
    get_status_token() {
      if [[ -z "$TAILSCALE_STATE" ]]; then
        return 1
      elif [[ "$TAILSCALE_STATE" == "enabled" ]]; then
        echo "enable"
      else
        echo "disable"
      fi
    }
    get_current_status() {
      if [[ "$(get_status_token)" == "enable" ]]; then
        echo "${green}${bold}Enabled${normal}"
      else
        echo "${yellow}${bold}Disabled${normal}"
      fi
    }
    OPTION="{{ ACTION }}"
    if [[ "$OPTION" == "help" ]]; then
      echo "Usage: ujust tailscale <option>"
      echo "  <option>: Specify the quick option to skip the prompt"
      echo "  Use 'status' to print the current portal token"
      echo "  Use 'enable' to enable Tailscale"
      echo "  Use 'disable' to disable Tailscale"
      exit 0
    elif [[ "$OPTION" == "status" ]]; then
      get_status_token
      exit $?
    elif [[ -z "$OPTION" ]]; then
      echo "${bold}Tailscale${normal}"
      echo "Current status: $(get_current_status)"
      OPTION=$(ugum choose "Enable" "Disable" "Exit without changes")
    fi
    case "$OPTION" in
      Enable|enable)
        sudo systemctl enable --now tailscaled.service
        ;;
      Disable|disable)
        sudo systemctl disable --now tailscaled.service
        ;;
      *)
        echo "No changes made."
        ;;
    esac

# Enable Framework Fan Control
[group("hardware")]
enable-framework-fan-control:
    systemctl enable --now fw-fanctrl.service

# Configure watchdog (default: enabled, recovers the system in the event of a malfunction)
[group("system")]
configure-watchdog ACTION="":
    #!/usr/bin/bash
    source /usr/lib/ujust/ujust.sh
    OPTION={{ ACTION }}
    get_status_token() {
      if [[ "$(cat /proc/cmdline)" =~ (nowatchdog|modprobe\.blacklist=(iTCO_wdt|sp5100_tco)) ]]; then
        echo "disable"
      else
        echo "enable"
      fi
    }
    get_current_status() {
      WATCHDOG_STATE="$(rpm-ostree kargs)"
      if [[ "$WATCHDOG_STATE" =~ (nowatchdog|modprobe\.blacklist=(iTCO_wdt|sp5100_tco)) ]]; then
        echo "${yellow}${bold}Disabled${normal}"
      else
        echo "${green}${bold}Enabled${normal}"
      fi
    }
    if [ "$OPTION" == "help" ]; then
      echo "Usage: ujust configure-watchdog <option>"
      echo "  <option>: Specify the quick option to skip the prompt"
      echo "  Use 'enable' to select Enable Watchdog"
      echo "  Use 'disable' to select Disable Watchdog"
      exit 0
    elif [ "$OPTION" == "status" ]; then
      get_status_token
      exit 0
    elif [ "$OPTION" == "" ]; then
      echo "${bold}Watchdog configuration${normal}"
      echo "Having the watchdog enabled will let it recover the system in the event of a malfunction, however"
      echo "disabling the watchdog can give a potential performance improvement due to fewer interrupts"
      echo "Watchdog is $(get_current_status)"
      OPTION=$(Choose "Enable Watchdog" "Disable Watchdog")
    fi
    if [[ "${OPTION,,}" =~ ^enable ]]; then
      CPU_MODEL=$(lscpu --json | jq -r '."lscpu"[7]."data"')
      WATCHDOG_KARGS="--delete-if-present=nowatchdog"
      if [[ "$CPU_MODEL" =~ "Intel" ]]; then
        WATCHDOG_KARGS="$WATCHDOG_KARGS --delete-if-present=modprobe.blacklist=iTCO_wdt"
      elif [[ "$CPU_MODEL" =~ "AMD" ]]; then
        WATCHDOG_KARGS="$WATCHDOG_KARGS --delete-if-present=modprobe.blacklist=sp5100_tco"
      fi
      rpm-ostree kargs $WATCHDOG_KARGS
    elif [[ "${OPTION,,}" =~ ^disable ]]; then
      CPU_MODEL=$(lscpu --json | jq -r '."lscpu"[7]."data"')
      WATCHDOG_KARGS="--append-if-missing=nowatchdog"
      if [[ "$CPU_MODEL" =~ "Intel" ]]; then
        WATCHDOG_KARGS="$WATCHDOG_KARGS --append-if-missing=modprobe.blacklist=iTCO_wdt"
      elif [[ "$CPU_MODEL" =~ "AMD" ]]; then
        WATCHDOG_KARGS="$WATCHDOG_KARGS --append-if-missing=modprobe.blacklist=sp5100_tco"
      fi
      rpm-ostree kargs $WATCHDOG_KARGS
    fi

# Configure AMD HDMI 2.1 (default: disabled, enables additional HDMI 2.1 features on AMD GPUs)
[group("hardware")]
configure-amd-hdmi21 ACTION="":
    #!/usr/bin/bash
    source /usr/lib/ujust/ujust.sh
    OPTION={{ ACTION }}
    get_status_token() {
      if [[ "$(cat /proc/cmdline)" =~ amdgpu\.dcfeaturemask=0x402 ]]; then
        echo "enable"
      else
        echo "disable"
      fi
    }
    get_current_status() {
      AMD_HDMI21_STATE="$(rpm-ostree kargs)"
      if [[ "$AMD_HDMI21_STATE" =~ amdgpu\.dcfeaturemask=0x402 ]]; then
        echo "${green}${bold}Enabled${normal}"
      else
        echo "${yellow}${bold}Disabled${normal}"
      fi
    }
    if [ "$OPTION" == "help" ]; then
      echo "Usage: ujust configure-amd-hdmi21 <option>"
      echo "  <option>: Specify the quick option to skip the prompt"
      echo "  Use 'status' to print the current status"
      echo "  Use 'enable' to select Enable AMD HDMI 2.1"
      echo "  Use 'disable' to select Disable AMD HDMI 2.1"
      exit 0
    elif [ "$OPTION" == "status" ]; then
      get_status_token
      exit 0
    elif [ "$OPTION" == "" ]; then
      echo "${bold}AMD HDMI 2.1 configuration${normal}"
      echo "Enabling this sets amdgpu.dcfeaturemask=0x402, which unlocks additional FreeSync"
      echo "functionality on AMD GPUs, however it may cause flickering or instability on some displays"
      echo "AMD HDMI 2.1 is $(get_current_status)"
      OPTION=$(Choose "Enable AMD HDMI 2.1" "Disable AMD HDMI 2.1")
    fi
    if [[ "${OPTION,,}" =~ ^enable ]]; then
      if [[ "$(rpm-ostree kargs)" =~ "amdgpu.dcfeaturemask" ]]; then
        echo "Kernel argument already present or has conflicts, aborting..."
        sleep 5
        exit 1
      fi
      rpm-ostree kargs --append-if-missing=amdgpu.dcfeaturemask=0x402
    elif [[ "${OPTION,,}" =~ ^disable ]]; then
      rpm-ostree kargs --delete-if-present=amdgpu.dcfeaturemask=0x402
    fi

# Configure snapshotting for /var/home
[group("system")]
configure-snapshots ACTION="":
    #!/usr/bin/bash
    source /usr/lib/ujust/ujust.sh
    OPTION={{ ACTION }}
    get_status_token() {
      configs="$(sed -n 's/^SNAPPER_CONFIGS="\([^"]*\)".*/\1/p' /etc/sysconfig/snapper 2>/dev/null || true)"
      if [[ " $configs " == *" root "* ]]; then
        echo "enable"
      else
        echo "disable"
      fi
    }
    get_current_status() {
      if [[ "$(get_status_token)" == "enable" ]]; then
        echo "${green}${bold}Enabled${normal}"
      else
        echo "${yellow}${bold}Disabled${normal}"
      fi
    }
    if [ "$OPTION" == "help" ]; then
      echo "Usage: ujust configure-snapshots <option>"
      echo "  <option>: Specify the quick option to skip the prompt"
      echo "  Use 'status' to print the current status"
      echo "  Use 'enable' to enable snapshotting of /var/home"
      echo "  Use 'disable' to disable snapshotting of /var/home"
      echo "  Use 'wipe' to disable snapshotting and remove all automatic snapshots of /var/home"
      exit 0
    elif [ "$OPTION" == "status" ]; then
      get_status_token
      exit 0
    elif [ "$OPTION" == "" ]; then
      echo "${bold}Snapper setup and configuration${normal}"
      echo "Current status: $(get_current_status)"
      OPTION=$(Choose "Enable Snapper" "Disable Snapper" "Wipe Snapper config and automatic snapshots")
    fi
    if [[ "${OPTION,,}" =~ ^enable ]]; then
      /usr/libexec/bazzite-snapper-config enable
    elif [[ "${OPTION,,}" =~ ^disable ]]; then
      /usr/libexec/bazzite-snapper-config disable
    elif [[ "${OPTION,,}" =~ ^wipe ]]; then
      /usr/libexec/bazzite-snapper-config wipe
    fi

# Configure Windows/Mac-like US international keyboard layout dead keys behavior
[group("system")]
configure-us-intl-dead-keys:
    #!/usr/bin/bash
    source /usr/lib/ujust/ujust.sh
    INPUT_MODULE_ENV_FILE="$HOME/.config/environment.d/90-fcitx.conf"
    XCOMPOSE_FILE="$HOME/.XCompose"
    XCOMPOSE_REMOTE_LOCATION="https://raw.githubusercontent.com/raelgc/win_us_intl/refs/heads/master/.XCompose"
    CURRENT="Not applied"
    CURRENT_COLOR=${red}
    if [[ -f "${INPUT_MODULE_ENV_FILE}" && -f "${XCOMPOSE_FILE}" ]]; then
        CURRENT="Applied"
        CURRENT_COLOR=${green}
    fi
    if [[ -z "$OPTION" ]]; then
        echo -e "US international dead keys behavior override: ${bold}${CURRENT_COLOR}${CURRENT}${normal}"
        echo ""
        echo "Applies a Windows/Mac-like behavior for US international keyboard layouts with dead keys."
        echo "When enabled, dead keys will produce accented characters directly (e.g., ' + e = é)."
        echo "This sets the fcitx input method (XMODIFIERS/XCOMPOSEFILE) and downloads a custom .XCompose file."
        echo "GTK/Qt/SDL IM module env vars are intentionally not set; apps use the native Wayland"
        echo "input method protocol via the compositor (KWin virtual keyboard) instead."
        echo ""
        echo "This requires the \"US International with dead keys\" input method keyboard layout to be selected"
        echo "in your system settings and will only take effect after a logout/restart."
        echo ""
        echo "Some flatpak applications (e.g. Discord) may not respect this setting due to sandboxing limitations."
        echo "Use the override option in this script to apply the env variables and mount the"
        echo "compose file into those applications."
        echo ""
        OPTION="$(ugum choose "Apply to user" "Remove from user" "Apply to flatpak environment" "Remove from flatpak environment" "Exit without saving")"
    fi
    case "$OPTION" in
        "Apply to user")
            curl -fsSL "${XCOMPOSE_REMOTE_LOCATION}" -o "${XCOMPOSE_FILE}"
            mkdir -p "$(dirname "${INPUT_MODULE_ENV_FILE}")"
            cat > "${INPUT_MODULE_ENV_FILE}" <<-EOF
    export XMODIFIERS=@im=fcitx
    export XCOMPOSEFILE=$HOME/.XCompose
    EOF
            echo "Please logout/restart for changes to take effect."
            ;;
        "Remove from user")
            rm -f "${INPUT_MODULE_ENV_FILE}" "${XCOMPOSE_FILE}"
            echo -e "US international dead keys behavior override ${bold}${red}removed${normal}."
            echo "Please logout/restart for changes to take effect."
            ;;
        "Apply to flatpak environment")
            SELECTION=$(flatpak list --columns=name,application | fzf)
            APP_ID=$(echo "${SELECTION}" | awk -F'\t' '{print $2}')
            if [[ -z "${APP_ID}" ]]; then
              echo "No app selected. Aborting."
              exit 0
            fi
            flatpak override --user --env=XMODIFIERS=@im=fcitx "${APP_ID}"
            flatpak override --user --env=XCOMPOSEFILE=$HOME/.XCompose "${APP_ID}"
            flatpak override --user --filesystem="$HOME/.XCompose:ro" "${APP_ID}"
            echo -e "Flatpak environment overrides ${bold}${green}applied${normal} to ${bold}${APP_ID}${normal}"
            ;;
        "Remove from flatpak environment")
            SELECTION=$(flatpak list --columns=name,application | fzf)
            APP_ID=$(echo "${SELECTION}" | awk -F'\t' '{print $2}')
            if [[ -z "${APP_ID}" ]]; then
              echo "No app selected. Aborting."
              exit 0
            fi
            # The IM module unsets also clean up overrides applied by older recipe versions.
            flatpak override --user --unset-env=GTK_IM_MODULE "${APP_ID}"
            flatpak override --user --unset-env=QT_IM_MODULE "${APP_ID}"
            flatpak override --user --unset-env=SDL_IM_MODULE "${APP_ID}"
            flatpak override --user --unset-env=XMODIFIERS "${APP_ID}"
            flatpak override --user --unset-env=XCOMPOSEFILE "${APP_ID}"
            flatpak override --user --nofilesystem="$HOME/.XCompose" "${APP_ID}"
            echo -e "Flatpak environment overrides ${bold}${red}removed${normal} from ${bold}${APP_ID}${normal}"
            ;;
        *)
            echo "No changes made."
            ;;
    esac

# Enable a Bluefin-style CLI experience
[group("development")]
bazzite-cli ACTION="":
    #!/usr/bin/bash
    #shellcheck disable=SC2154

    set -eou pipefail

    # Source libujust for colors/ugum
    source /usr/lib/ujust/ujust.sh
    OPTION="{{ ACTION }}"

    # Exit Handling
    function Exiting(){
        printf "%s%sExiting...%s\n" "${red}" "${bold}" "${normal}"
        printf "Rerun script with %s%sujust bazzite-cli%s\n" "${blue}" "${bold}" "${normal}"
        exit 0
    }

    # Trap function
    function ctrl_c(){
        printf "\nSignal SIGINT caught\n"
        Exiting
    }

    # Brew Bundle Install
    function brew-bundle(){
    echo 'Installing bling from Homebrew 🍻🍻🍻'
    brew bundle --file /usr/share/ublue-os/homebrew/bazzite-cli.Brewfile --verbose
    }

    # Check if bling is already sourced
    function check-bling() {
    shell="$1"
    if [[ "${shell}" == "fish" ]]; then
        line=$(grep -n "source /usr/share/bazzite-cli/bling.fish" \
            "${XDG_CONFIG_HOME:-$HOME/.config}/fish/config.fish" \
            | grep -Eo '^[^:]+')
        if [[ -n "${line}" ]]; then
            return 1;
        fi
        return 0;
    elif [[ "${shell}" == "zsh" ]]; then
        line=$(grep -n "source /usr/share/bazzite-cli/bling.sh" \
            "${ZDOTDIR:-$HOME}/.zshrc" \
            | grep -Eo '^[^:]+')
        if [[ -n "${line}" ]]; then
            return 1;
        fi
        return 0;
    elif [[ "${shell}" == "bash" ]]; then
        line=$(grep -n "source /usr/share/bazzite-cli/bling.sh" \
            "${HOME}/.bashrc" \
            | grep -Eo '^[^:]+')
        if [[ -n "${line}" ]]; then
            return 1;
        fi
        return 0;
    else
        echo 'Unknown Shell ... You are on your own'
        exit 1;
    fi
    }

    # Add Bling
    function add-bling(){
    shell="$1"
    if ! brew-bundle; then
        Exiting
    fi
    echo 'Setting up your Shell 🐚🐚🐚'
    if [[ "${shell}" == "fish" ]]; then
        echo 'Adding bling to your config.fish 🐟🐟🐟'
        cat<<-EOF >> "${XDG_CONFIG_HOME:-$HOME/.config}/fish/config.fish"
    ### bling.fish source start
    test -f /usr/share/bazzite-cli/bling.fish && source /usr/share/bazzite-cli/bling.fish
    ### bling.fish source end
    EOF
    elif [[ "${shell}" == "zsh" ]]; then
        echo 'Adding bling to your .zshrc 💤💤💤'
        cat<<-EOF >> "${ZDOTDIR:-$HOME}/.zshrc"
    ### bling.sh source start
    test -f /usr/share/bazzite-cli/bling.sh && source /usr/share/bazzite-cli/bling.sh
    ### bling.sh source end
    EOF
    elif [[ "${shell}" == "bash" ]]; then
        echo 'Adding bling to your .bashrc 💥💥💥'
        cat<<-EOF >> "${HOME}/.bashrc"
    ### bling.sh source start
    test -f /usr/share/bazzite-cli/bling.sh && source /usr/share/bazzite-cli/bling.sh
    ### bling.sh source end
    EOF
    else
        echo 'Unknown Shell ... You are on your own'
    fi
    }

    # Remove bling, handle if old method
    function remove-bling(){
    shell="$1"
    local line=""
    if [[ "${shell}" == "fish" ]]; then
        sed -i '/### bling.fish source start/,/### bling.fish source end/d' \
            "${XDG_CONFIG_HOME:-$HOME/.config}/fish/config.fish" \
            || \
            { line=$(grep -n "source /usr/share/bazzite-cli/bling.fish" \
            "${XDG_CONFIG_HOME:-$HOME/.config}/fish/config.fish" \
            | grep -Eo '^[^:]+' | head -n1) && [[ -n "${line}" ]] && sed -i "${line}"d \
            "${XDG_CONFIG_HOME:-$HOME/.config}/fish/config.fish"; }
    elif [[ "${shell}" == "zsh" ]]; then
        sed -i '/### bling.sh source start/,/### bling.sh source end/d' \
            "${ZDOTDIR:-$HOME}/.zshrc" \
            || \
            { line=$(grep -n "source /usr/share/bazzite-cli/bling.sh" \
            "${ZDOTDIR:-$HOME}/.zshrc" \
            | grep -Eo '^[^:]+' | head -n1) && [[ -n "${line}" ]] && sed -i "${line}"d \
            "${ZDOTDIR:-$HOME}/.zshrc"; }
    elif [[ "${shell}" == "bash" ]]; then
        sed -i '/### bling.sh source start/,/### bling.sh source end/d' \
            "${HOME}/.bashrc" \
            || \
            { line=$(grep -n "source /usr/share/bazzite-cli/bling.sh" \
            "${HOME}/.bashrc" \
            | grep -Eo '^[^:]+' | head -n1) && [[ -n "${line}" ]] && sed -i "${line}"d \
            "${HOME}/.bashrc"; }
    fi
    }

    # Main function.
    function main(){

    # Get Shell
    shell=$(basename "$SHELL")
    reentry="$1"

    # ugum enable/disable
    if [[ -n "${OPTION}" ]]; then
        CHOICE="${OPTION,,}"
    else
        clear
        if [[ -n "${reentry:-}" ]]; then
            printf "%s%s%s\n\n" "${bold}" "$reentry" "$normal"
        fi

        # Check if bling is enabled and display
        printf "Shell:\t%s%s%s%s\n" "${green}" "${bold}" "${shell}" "${normal}"
        if ! check-bling "${shell}"; then
            printf "Bling:\t%s%sEnabled%s\n" "${green}" "${bold}" "${normal}"
        else
            printf "Bling:\t%s%sDisabled%s\n" "${red}" "${bold}" "${normal}"
        fi

        CHOICE=$(Choose enable disable cancel)
    fi

    # Enable/Disable. Recurse if bad option.
    if [[ "${CHOICE}" == "enable" ]]; then
        if check-bling "${shell}"; then
            trap ctrl_c SIGINT
            add-bling "${shell}"
            printf "%s%sInstallation Complete%s ... please close and reopen your terminal!" "${green}" "${bold}" "${normal}"
        elif [[ -n "${OPTION}" ]]; then
            printf "%s%sBling is already configured ...%s\n" "${yellow}" "${bold}" "${normal}"
        else
            main "Bling is already configured ..."
        fi
    elif [[ "${CHOICE}" == "disable" ]]; then
        if check-bling "${shell}"; then
            if [[ -n "${OPTION}" ]]; then
                printf "%s%sBling is not yet configured ...%s\n" "${yellow}" "${bold}" "${normal}"
            else
                main "Bling is not yet configured ..."
            fi
        else
            remove-bling "${shell}"
            trap ctrl_c SIGINT
            printf "%s%sBling Removed%s ... please close and reopen your terminal\n" "${red}" "${bold}" "${normal}"
        fi
    else
        Exiting
    fi
    }

    # Entrypoint
    case "${OPTION,,}" in
      enable|disable|"")
        main ""
        ;;
      help)
        echo "Usage: ujust bazzite-cli <option>"
        echo "  <option>: Specify the quick option to skip the prompt"
        echo "  Use 'enable' to enable Bazzite CLI shell enhancements"
        echo "  Use 'disable' to disable Bazzite CLI shell enhancements"
        ;;
      *)
        echo "Invalid option: $OPTION"
        echo "Usage: ujust bazzite-cli [enable|disable]"
        exit 1
        ;;
    esac

# Manage password prompt feedback in terminal, where sudo password prompts will display asterisks when enabled. Options: on | off
[group("development")]
password-feedback ACTION="":
    #!/usr/bin/bash
    source /usr/lib/ujust/ujust.sh
    PWFEEDBACK_FILE="/etc/sudoers.d/enable-pwfeedback"
    OPTION={{ ACTION }}
    if [ "$OPTION" = "help" ]; then
      echo "Usage: ujust password-feedback <option>"
      echo "  <option>: Specify the quick option to skip the toggle behavior"
      echo "  Use 'on' to show password asterisks in sudo prompts"
      echo "  Use 'off' to hide password asterisks in sudo prompts"
      exit 0
    elif [ -z "$OPTION" ]; then
      OPTION=$(ugum choose "Show password asterisks" "Hide password asterisks" "Exit without changes")
      case "$OPTION" in
        "Show password asterisks")
          OPTION="on"
          ;;
        "Hide password asterisks")
          OPTION="off"
          ;;
        *)
          echo "No changes made."
          exit 0
          ;;
      esac
    fi
    if [ "$OPTION" = "on" ]; then
      echo 'Defaults pwfeedback' | sudo tee $PWFEEDBACK_FILE
      echo "enabled, restart terminal to see changes"
    elif [ "$OPTION" = "off" ]; then
      sudo rm -f $PWFEEDBACK_FILE
      echo "disabled pwfeedback. restart your terminal to see changes"
    elif sudo test -f $PWFEEDBACK_FILE; then
      sudo rm -f $PWFEEDBACK_FILE
      echo "disabled pwfeedback. restart your terminal to see changes"
    else
      echo 'Defaults pwfeedback' | sudo tee $PWFEEDBACK_FILE
      echo "enabled, restart terminal to see changes"
    fi

# Manage global Proton DLSS upgrade; updates DLSS DLLs for Proton. Options: enable | disable
[group("gaming")]
global-dlss ACTION="":
    #!/usr/bin/bash
    set -euo pipefail
    source /usr/lib/ujust/ujust.sh
    FILE="$HOME/.config/environment.d/99-proton-dlss.conf"
    CURRENT="Disabled"
    if [[ -f "$FILE" ]]; then
        CURRENT="Enabled"
    fi
    OPTION="{{ ACTION }}"
    if [[ -z "$OPTION" ]]; then
        echo -e "${bold}Global DLSS Upgrade:${normal} $CURRENT"
        echo ""
        echo "Enables Proton to use the latest NVIDIA DLSS runtime/DLLs."
        echo "Automatically fetches and replaces DLSS DLLs."
        echo "Only compatible with Proton GE, Proton EM, or similar forks."
        echo ""
        OPTION="$(ugum choose "Enable" "Disable" "Exit without saving")"
    fi
    case "$OPTION" in
        Enable|enable)
            mkdir -p "$HOME/.config/environment.d"
            echo "PROTON_DLSS_UPGRADE=1" > "$FILE"
            echo -e "${green}${bold}Enabled${normal}: PROTON_DLSS_UPGRADE=1"
            echo "You may need to restart Steam for changes to take effect."
            ;;
        Disable|disable)
            rm -f "$FILE"
            echo -e "${red}${bold}Disabled${normal}: PROTON_DLSS_UPGRADE removed"
            ;;
        *)
            echo "No changes made."
            ;;
    esac

# Toggle whether Steam launches with the -steamdeck flag, which causes Big Picture / Game Mode to emulate Steam Deck behavior. Disabling this can prevent games from forcing Steam Deck-specific assets, such as lower-resolution textures.
[group("gaming")]
_toggle-steamdeck-alias:
    #!/usr/bin/bash
    # Toggles whether Steam presents the system as a Steam Deck via -steamdeck
    override_flag="$HOME/.config/bazzite/disable_steamdeck_flag"
    session_dir="$HOME/.config/gamescope-session-plus/sessions.d"
    session_file="$session_dir/steam"
    mkdir -p "$(dirname "$override_flag")"
    mkdir -p "$session_dir"
    cat > "$session_file" <<'EOF'
    DECK_OVERRIDE_FLAG="$HOME/.config/bazzite/disable_steamdeck_flag"
    if [[ ! -f "$DECK_OVERRIDE_FLAG" ]]; then
      export CLIENTCMD="steam -gamepadui -steamos3 -steampal -steamdeck"
    else
      export CLIENTCMD="steam -gamepadui -steamos3 -steampal"
    fi
    EOF
    current_status="Enabled"
    if [[ -f "$override_flag" ]]; then
      current_status="Disabled"
    fi
    echo -e "\nCurrent Steam Deck presentation mode: $current_status\n"
    CHOICE=$(ugum choose \
      "Present as Steam Deck (Enable -steamdeck)" \
      "Do Not Present as Steam Deck (Disable -steamdeck)" \
      "Exit without changes")
    case "$CHOICE" in
      "Present as Steam Deck (Enable -steamdeck)")
        if [[ -f "$override_flag" ]]; then
          rm -f "$override_flag"
          echo -e "\nSteam Deck presentation ENABLED. (-steamdeck will be passed to Steam)\n"
          echo "Reboot your system for the change to take effect."
        else
          echo -e "\nAlready enabled.\n"
        fi
        ;;
      "Do Not Present as Steam Deck (Disable -steamdeck)")
        touch "$override_flag"
        echo -e "\nSteam Deck presentation DISABLED. (-steamdeck will NOT be passed to Steam)\n"
        echo "Reboot your system for the change to take effect."
        ;;
      "Exit without changes")
        echo "No changes made."
        ;;
      *)
        echo "Invalid choice. Exiting."
        ;;
    esac

# get logs for this boot and last boot, cleanly output in terminal as pastebin links, to simplify troubleshooting and issue reporting.
[group("utilities")]
get-logs:
    #!/bin/bash
    set -euo pipefail
    source /usr/lib/ujust/ujust.sh
    check_url_accessible() {
      url=$1
     if curl --connect-timeout 10 --max-time 15 --silent --head  --output /dev/null "$url" ; then
         return 0
     else
         echo "URL $url is not reachable."
         return 1
     fi
    }
    if ! check_url_accessible https://centos.org/; then
      echo "Could not upload logs. Please check your internet connection and try again."
      exit 7
    fi
    echo -e "${red}${bold}Generating and uploading system information and logs for Bazzite Support...${normal}"
    echo " "
    # Upload system status information
    system_information=$({
      echo "rpm-ostree status"
      echo "-----------------"
      rpm-ostree status
      echo
      echo "fastfetch"
      echo "---------"
      \fastfetch --config none --logo none --pipe --structure-disabled colors
    } | fpaste 2>/dev/null)
    echo -e "${bold}System Information:${normal} $system_information"
    echo " "
    # Get logs for this boot
    this_boot_logs=$(journalctl -b | fpaste 2>/dev/null)
    echo -e "${bold}Logs This Boot:${normal} $this_boot_logs"
    echo " "
    # Get logs for last boot
    last_boot_logs=$(journalctl -b -1 | fpaste 2>/dev/null)
    echo -e "${bold}Logs Last Boot:${normal} $last_boot_logs"
    echo " "
    # Concatenate all outputs and copy to clipboard
    {
      echo "System Information: $system_information"
      echo "Logs This Boot: $this_boot_logs"
      echo
      echo "Logs Last Boot: $last_boot_logs"
    } | wl-copy
    echo -e "${lightgreen}${bold}Logs and system information have been uploaded, and the links have been copied to your clipboard.\nPlease provide them to Bazzite Support for further help.${normal}"

# Kills all processes related to wine and proton. This forces it to restart next time you launch the game (you might still have to press STOP in steam to kill the game binary)
[group("gaming")]
fix-proton-hang:
    #!/usr/bin/bash
    PROTONCORE=(pv-bwrap pressure-vessel reaper explorer.exe rpcss.exe plugplay.exe services.exe svchost.exe winedevice.exe winedevice.exe wineserver)
    for PROG in "${PROTONCORE[@]}"; do
      killall -9 "$PROG"
    done

# Reset the Steam folder back to a fresh state
[group("gaming")]
fix-reset-steam:
    #!/usr/bin/bash
    source /usr/lib/ujust/ujust.sh
    STEAMPATH="$HOME/.local/share/Steam"
    # Get a list of the contents of steams top level directory except a list of folders/files we can skip to avoid losing data
    STEAMFILES=$(ls ~/.local/share/Steam/ | grep -vP "(userdata|compatibilitytools\.d|config|controller_base|steamapps|music)")
    echo "This script will ${b}remove${n} a bunch of files from $STEAMPATH and sign you out of steam!"
    echo "However your games, music, saves, controller profiles and compatibilitytools/custom-proton will not be touched."
    echo "To cancel and abort this operation press CTRL+C now, to continue press ENTER."
    read i
    killall -9 steam
    sleep 1
    echo "Resetting Steam to a freshly installed state."
    # Loop through each file and process it
    for STEAMFILE in $STEAMFILES
    do
      if [ -d "$STEAMPATH/$STEAMFILE" ]; then
        rm -rv "$STEAMPATH/$STEAMFILE"
      elif [ -f "$STEAMPATH/$STEAMFILE" ]; then
        rm -v "$STEAMPATH/$STEAMFILE"
      fi
    done
    sleep 1
    bazzite-steam --disable-firstrun &
    exit 0

# Toggle Bluetooth headset profile mode. If enabled, mic will be disabled on the Bluetooth device preventing the switch to headset profile, which has poor audio quality. Disable to restore mic functionality.
[group("audio")]
toggle-bt-mic ACTION="":
    #!/usr/bin/bash
    source /usr/lib/ujust/ujust.sh
    CONFIG_FILE="/etc/wireplumber/wireplumber.conf.d/51-mitigate-annoying-profile-switch.conf"
    OPTION="{{ ACTION }}"
    # Check current status
    CURRENT_STATE="Disabled"
    if [ -f "$CONFIG_FILE" ]; then
      CURRENT_STATE="Enabled"
    fi

    if [ "$OPTION" == "help" ]; then
      echo "Usage: ujust toggle-bt-mic <option>"
      echo "  <option>: Specify the option to skip the interactive prompt"
      echo "  Use 'status' to print the current portal status"
      echo "  Use 'enable' to disable Bluetooth headset profile switching"
      echo "  Use 'disable' to restore Bluetooth headset profile switching"
      exit 0
    elif [ "$OPTION" == "status" ]; then
      if [ "$CURRENT_STATE" == "Enabled" ]; then
        echo "enable"
      else
        echo "disable"
      fi
      exit 0
    fi

    # Prompt user for action
    if [ "$OPTION" == "" ]; then
      echo "Enable or Disable Bluetooth headset profile mitigation?"
      if [ "$CURRENT_STATE" == "Enabled" ]; then
        echo -e "${bold}Bluetooth headset profile mitigation:${normal} ${green}${CURRENT_STATE}${normal}"
      else
        echo -e "${bold}Bluetooth headset profile mitigation:${normal} ${red}${CURRENT_STATE}${normal}"
      fi
      OPTION=$(ugum choose Enable Disable)
    fi

    if [[ "${OPTION,,}" == "enable" ]]; then
      echo "You chose to enable mitigation. This will disable headset mic functionality."
      echo "Requesting root privileges..."
      sudo mkdir -p "$(dirname "$CONFIG_FILE")"
      echo 'wireplumber.settings = {' | sudo tee "$CONFIG_FILE" > /dev/null
      echo '  bluetooth.autoswitch-to-headset-profile = false' | sudo tee -a "$CONFIG_FILE" > /dev/null
      echo '}' | sudo tee -a "$CONFIG_FILE" > /dev/null
      echo '' | sudo tee -a "$CONFIG_FILE" > /dev/null
      echo 'monitor.bluez.properties = {' | sudo tee -a "$CONFIG_FILE" > /dev/null
      echo '  bluez5.roles = [ a2dp_sink a2dp_source ]' | sudo tee -a "$CONFIG_FILE" > /dev/null
      echo '}' | sudo tee -a "$CONFIG_FILE" > /dev/null
      systemctl --user restart wireplumber
      echo "Mitigation has been ${green}${b}enabled${n}. Headset profile switching is now disabled."
    elif [[ "${OPTION,,}" == "disable" ]]; then
      echo "You chose to disable mitigation. This will restore headset mic functionality."
      echo "Requesting root privileges..."
      if sudo rm -f "$CONFIG_FILE"; then
        systemctl --user restart wireplumber
        echo "Mitigation has been ${red}${b}disabled${n}. Headset profile switching is now allowed."
      else
        echo "Failed to disable mitigation. Ensure you have sufficient permissions."
      fi
    else
      echo "No changes were made."
    fi

# Manage wake-on-lan functionality. Options: status | enable | disable | force-enable
wol ACTION="":
    #!/usr/bin/bash
    source /usr/lib/ujust/ujust.sh
    CONFIG_FILE="/etc/udev/rules.d/81-wol.rules"
    SERVICE_FILE="/etc/systemd/system/force-wol.service"
    FORCE_WOL_LINK="/etc/systemd/system/multi-user.target.wants/force-wol.service"
    get_status_token() {
      if [[ -L "$FORCE_WOL_LINK" ]]; then
        echo "force-enable"
      elif [[ -f "$CONFIG_FILE" ]]; then
        echo "enable"
      else
        echo "disable"
      fi
    }
    get_current_status() {
      case "$(get_status_token)" in
        force-enable)
          echo "Force-Enabled"
          ;;
        enable)
          echo "Enabled"
          ;;
        *)
          echo "Disabled"
          ;;
      esac
    }
    OPTION="{{ ACTION }}"
    if [ "$OPTION" == "help" ]; then
      echo "Usage: ujust wol <option>"
      echo "  <option>: Specify the quick option to skip the prompt"
      echo "  Use 'enable' to enable Wake-on-LAN"
      echo "  Use 'disable' to disable Wake-on-LAN"
      echo "  Use 'force-enable' to force-enable Wake-on-LAN (persists across reboots)"
      exit 0
    elif [ "$OPTION" == "status" ]; then
      get_status_token
      exit $?
    fi
    INTERFACE=$(ip link show | awk '/state UP/ {print $2}' | tr -d ':' | grep -E '^(en|eth)')
    if [[ -z "$INTERFACE" ]]; then
      echo -e "${bold}No active Ethernet interface found.${normal}"
      echo "Please ensure your Ethernet connection is enabled or connected."
      echo "Exiting without making any changes."
      exit 0
    fi
    if [ -z "$OPTION" ]; then
      echo "Wake-on-LAN is currently: ${bold}$(get_current_status)${normal}"
      echo "Enable, Disable Wake-on-LAN, Force-Enable, or Exit without saving?"
      echo "Note: Force-Enable will make WOL persist across reboots"
      OPTION=$(ugum choose Enable Disable Force-Enable Exit)
    fi
    if [[ "${OPTION,,}" == "enable" ]]; then
      echo "You chose to enable Wake-on-LAN."
      echo "Requesting root privileges..."
      sudo ethtool -s $INTERFACE wol g
      if ! grep -q "$INTERFACE" "$CONFIG_FILE" 2>/dev/null; then
        echo "Creating udev rule to make this setting persistent..."
        echo "ACTION==\"add\", SUBSYSTEM==\"net\", NAME==\"$INTERFACE\", RUN+=\"/usr/bin/ethtool -s \$name wol g\"" | sudo tee "$CONFIG_FILE" > /dev/null
      fi
      echo "Wake-on-LAN has been ${green}${bold}enabled${normal}."
    elif [[ "${OPTION,,}" == "disable" ]]; then
      echo "You chose to disable Wake-on-LAN."
      echo "Requesting root privileges..."
      sudo ethtool -s $INTERFACE wol d
      if [[ -f "$CONFIG_FILE" ]]; then
        echo "Removing udev rule to disable persistence..."
        sudo rm -f "$CONFIG_FILE"
      fi
      if systemctl is-enabled force-wol.service &>/dev/null; then
        sudo systemctl disable force-wol.service
        echo "Force-WOL service has been disabled."
      fi
      echo "Wake-on-LAN has been ${red}${bold}disabled${normal}."
    elif [[ "${OPTION,,}" == "force-enable" ]]; then
      echo "You chose to force-enable wake on LAN."
      echo "Requesting root privileges..."
      if [ -f "/etc/systemd/system/force-wol.service" ]; then
        echo "Removing deprecated service file"
        sudo rm "/etc/systemd/system/force-wol.service"
      fi
      sudo systemctl daemon-reload
      sudo systemctl enable --now force-wol.service
      echo "Wake on LAN force-enabled: ${green}${bold}force-wol.service${normal}"
    else
      echo "No changes were made."
    fi

# enable or disable a fix for 7th and 8th generation Intel chips not being able to sleep
[group("hardware")]
toggle-i915-sleep-fix ACTION="":
    #!/usr/bin/bash
    source /usr/lib/ujust/ujust.sh
    OPTION="{{ ACTION }}"

    # Explain the purpose of the script
    if [ "$OPTION" != "status" ]; then
      echo -e "This script manages the i915.enable_dc kernel parameter, which controls a power-saving feature for Intel graphics"
      echo -e "Enabling this setting can reduce power consumption, but may cause issues like random reboots or failed suspend on certain devices"
      echo -e "Disabling it ensures stability at the cost of slightly higher power usage"
    fi

    # Get the current i915.enable_dc setting
    get_current_status() {
      local karg_status
      local kargs
      kargs=$(rpm-ostree kargs 2>/dev/null)
      if [[ -z "$kargs" ]]; then
        kargs=$(cat /proc/cmdline)
      fi
      karg_status=$(grep -o 'i915.enable_dc=[-0-9]' <<< "$kargs" | tail -n1 | cut -d= -f2)
      if [[ -z "$karg_status" ]]; then
        echo "Not Set"
      else
        echo "$karg_status"
      fi
    }

    get_status_token() {
      local current_status
      current_status=$(get_current_status)
      case "$current_status" in
        -1)
          echo "auto"
          ;;
        0)
          echo "disable"
          ;;
        1)
          echo "level-1"
          ;;
        2)
          echo "level-2"
          ;;
        3)
          echo "level-3"
          ;;
        4)
          echo "level-4"
          ;;
        *)
          echo "unset"
          ;;
      esac
    }

    if [ "$OPTION" == "help" ]; then
      echo "Usage: ujust toggle-i915-sleep-fix <option>"
      echo "  <option>: Specify the option to skip the interactive prompt"
      echo "  Use 'status' to print the current portal status"
      echo "  Use 'auto' to set i915.enable_dc=-1"
      echo "  Use 'disable' to set i915.enable_dc=0"
      echo "  Use 'level-1' to set i915.enable_dc=1"
      echo "  Use 'level-2' to set i915.enable_dc=2"
      echo "  Use 'level-3' to set i915.enable_dc=3"
      echo "  Use 'level-4' to set i915.enable_dc=4"
      echo "  Use 'unset' to remove i915.enable_dc"
      exit 0
    elif [ "$OPTION" == "status" ]; then
      get_status_token
      exit 0
    fi

    # Toggle i915.enable_dc kernel parameter
    update_karg() {
      local new_value=$1
      if [[ $new_value -ge 0 && $new_value -le 4 ]]; then
        echo -e "\nYou are setting power-saving mode (i915.enable_dc=$new_value).\n"
        if [[ $new_value -eq 0 ]]; then
          echo -e "This disables power-saving mode and prioritizes stability.\n"
        elif [[ $new_value -eq 1 ]]; then
          echo -e "This enables basic power-saving mode but may cause minor stability issues.\n"
        elif [[ $new_value -ge 2 ]]; then
          echo -e "This enables higher levels of power-saving mode, which may impact stability further.\n"
        fi
      elif [[ $new_value -eq -1 ]]; then
        echo -e "\nYou are setting power-saving mode to auto (i915.enable_dc=-1).\n"
      else
        echo -e "\nInvalid value for i915.enable_dc. Please choose a valid value.\n"
        return
      fi
      rpm-ostree kargs \
        --delete-if-present="i915.enable_dc=-1" \
        --delete-if-present="i915.enable_dc=0" \
        --delete-if-present="i915.enable_dc=1" \
        --delete-if-present="i915.enable_dc=2" \
        --delete-if-present="i915.enable_dc=3" \
        --delete-if-present="i915.enable_dc=4" \
        --append-if-missing="i915.enable_dc=$new_value"
      echo -e "Kernel parameter updated. Reboot required to apply changes."
    }
    # Prompt user for action
    if [ "$OPTION" == "" ]; then
      current_status=$(get_current_status)
      if [ "$current_status" == "Not Set" ]; then
        echo -e "${bold}Current i915.enable_dc setting:${normal} ${red}$current_status${normal}"
      else
        echo -e "${bold}Current i915.enable_dc setting:${normal} ${green}$current_status${normal}"
      fi
      CHOICE=$(ugum choose "Set to Auto (i915.enable_dc=-1)" "Disable Power Saving (i915.enable_dc=0)" "Set to Level 1 (i915.enable_dc=1)" "Set to Level 2 (i915.enable_dc=2)" "Set to Level 3 (i915.enable_dc=3)" "Set to Level 4 (i915.enable_dc=4)" "Unset Parameter" "Exit without changes")
    else
      CHOICE="$OPTION"
    fi

    case "$CHOICE" in
      "Set to Auto (i915.enable_dc=-1)"|auto|-1)
        echo "Setting power-saving mode to auto (i915.enable_dc=-1)..."
        update_karg -1
        ;;
      "Disable Power Saving (i915.enable_dc=0)"|disable|0)
        echo "Disabling power-saving mode (i915.enable_dc=0)..."
        update_karg 0
        ;;
      "Set to Level 1 (i915.enable_dc=1)"|level-1|1)
        echo "Setting power-saving mode to level 1 (i915.enable_dc=1)..."
        update_karg 1
        ;;
      "Set to Level 2 (i915.enable_dc=2)"|level-2|2)
        echo "Setting power-saving mode to level 2 (i915.enable_dc=2)..."
        update_karg 2
        ;;
      "Set to Level 3 (i915.enable_dc=3)"|level-3|3)
        echo "Setting power-saving mode to level 3 (i915.enable_dc=3)..."
        update_karg 3
        ;;
      "Set to Level 4 (i915.enable_dc=4)"|level-4|4)
        echo "Setting power-saving mode to level 4 (i915.enable_dc=4)..."
        update_karg 4
        ;;
      "Unset Parameter"|unset)
        echo "Unsetting i915.enable_dc..."
        rpm-ostree kargs \
          --delete-if-present="i915.enable_dc=-1" \
          --delete-if-present="i915.enable_dc=0" \
          --delete-if-present="i915.enable_dc=1" \
          --delete-if-present="i915.enable_dc=2" \
          --delete-if-present="i915.enable_dc=3" \
          --delete-if-present="i915.enable_dc=4"
        echo -e "Kernel parameter unset. Reboot required to apply changes."
        ;;
      "Exit without changes")
        echo "No changes made."
        ;;
      *)
        echo "Invalid choice. Exiting without changes."
        ;;
    esac

# Toggle GPP0 wakeup fix to prevent unwanted system wake-ups, primarily affects Gigabyte motherboards.
[group("hardware")]
toggle-gigabyte-wake-fix:
    #!/usr/bin/bash
    source /usr/lib/ujust/ujust.sh
    SERVICE_FILE="/etc/systemd/system/biosWakeupWorkaround.service"

    if systemctl is-enabled biosWakeupWorkaround.service &>/dev/null; then
      echo "Current status: ${green}${bold}enabled${normal}"
      CHOICE=$(ugum choose "Disable GPP0 wakeup fix" "Exit without changes")
      if [[ "$CHOICE" == "Disable GPP0 wakeup fix" ]]; then
        sudo systemctl disable --now biosWakeupWorkaround.service
        sudo rm -f "$SERVICE_FILE"
        sudo systemctl daemon-reload
        echo "GPP0 wakeup fix ${red}${bold}disabled${normal} and service file removed."
      else
        echo "No changes made."
      fi
    else
      echo "Current status: ${red}${bold}disabled${normal}"
      CHOICE=$(ugum choose "Enable GPP0 wakeup fix" "Exit without changes")
      if [[ "$CHOICE" == "Enable GPP0 wakeup fix" ]]; then
        {
          echo "[Unit]"
          echo "Description=Workaround for Gigabyte BIOS sleep/wakeup bug"
          echo ""
          echo "[Service]"
          echo "Type=oneshot"
          echo 'ExecStart=/bin/sh -c '"'"'if grep GPP0 /proc/acpi/wakeup | grep -q enabled; then echo GPP0 > /proc/acpi/wakeup; fi'"'"
          echo ""
          echo "[Install]"
          echo "WantedBy=multi-user.target"
        } | sudo tee "$SERVICE_FILE" > /dev/null
        sudo systemctl daemon-reload
        sudo systemctl enable --now biosWakeupWorkaround.service
        echo "GPP0 wakeup fix ${green}${bold}enabled${normal}."
      else
        echo "No changes made."
      fi
    fi

# Manage Steam game shortcuts on the Desktop. Usage: just steam-icons [command] (list, remove, enable, disable). Options: status | remove | enable | disable
steam-icons ACTION="":
    #!/usr/bin/bash
    source /usr/lib/ujust/ujust.sh
    DESKTOP_DIR="$HOME/Desktop"
    SERVICE_NAME="steam-icons-cleanup.service"
    get_status_token() {
      if systemctl --user is-enabled "$SERVICE_NAME" &>/dev/null; then
        echo "enable"
      else
        echo "disable"
      fi
    }
    get_current_status() {
      if [[ "$(get_status_token)" == "enable" ]]; then
        echo "enabled"
      else
        echo "disabled"
      fi
    }
    OPTION={{ ACTION }}
    # Function to count and list Steam shortcuts
    list_shortcuts() {
      STEAM_SHORTCUTS=()
      while IFS= read -r shortcut; do
      if grep -q "Comment=Play this game on Steam" "$shortcut" 2>/dev/null; then
        STEAM_SHORTCUTS+=("$shortcut")
      fi
      done < <(find "$DESKTOP_DIR" -name "*.desktop" -type f 2>/dev/null)
      SHORTCUT_COUNT=${#STEAM_SHORTCUTS[@]}
      if [[ $SHORTCUT_COUNT -eq 0 ]]; then
      echo "No Steam game shortcuts found on the Desktop."
      return 0
      fi
      echo -e "${b}Found $SHORTCUT_COUNT Steam game shortcuts on your Desktop:${n}"
      for shortcut in "${STEAM_SHORTCUTS[@]}"; do
      GAME_NAME=$(grep "^Name=" "$shortcut" | sed 's/^Name=//')
      echo "- $GAME_NAME"
      done
      echo ""
      return $SHORTCUT_COUNT
    }
    # Function to remove all shortcuts
    remove_all_shortcuts() {
      STEAM_SHORTCUTS=()
      while IFS= read -r shortcut; do
      if grep -q "Comment=Play this game on Steam" "$shortcut" 2>/dev/null; then
        STEAM_SHORTCUTS+=("$shortcut")
      fi
      done < <(find "$DESKTOP_DIR" -name "*.desktop" -type f 2>/dev/null)
      SHORTCUT_COUNT=${#STEAM_SHORTCUTS[@]}
      if [[ $SHORTCUT_COUNT -eq 0 ]]; then
      echo "No Steam game shortcuts found on the Desktop."
      return
      fi
      for shortcut in "${STEAM_SHORTCUTS[@]}"; do
      GAME_NAME=$(grep "^Name=" "$shortcut" | sed 's/^Name=//')
      rm -f "$shortcut"
      done
      echo -e "${green}${b}Successfully removed $SHORTCUT_COUNT Steam game shortcuts.${n}"
    }
    # Check if auto-cleanup service is enabled
    SERVICE_STATUS="$(get_current_status)"
    # Process direct command arguments
    if [ "$OPTION" == "help" ]; then
      echo "Usage: just steam-icons [command]"
      echo "Commands:"
      echo "  list     - List all Steam shortcuts on Desktop"
      echo "  remove   - Remove all Steam shortcuts"
      echo "  enable   - Enable automatic cleanup on login"
      echo "  disable  - Disable automatic cleanup"
      echo "  help     - Show this help message"
      exit 0
    elif [ "$OPTION" == "status" ]; then
      get_status_token
      exit $?
    elif [ "$OPTION" == "list" ]; then
      list_shortcuts
      exit 0
    elif [ "$OPTION" == "remove" ]; then
      remove_all_shortcuts
      exit 0
    elif [ "$OPTION" == "enable" ]; then
      systemctl --user enable --now "$SERVICE_NAME"
      echo -e "${green}${b}Auto-cleanup enabled.${n} Steam game shortcuts will be automatically removed at login."
      exit 0
    elif [ "$OPTION" == "disable" ]; then
      systemctl --user disable --now "$SERVICE_NAME" 2>/dev/null || true
      echo -e "${red}${b}Auto-cleanup disabled.${n} Steam game shortcuts will no longer be automatically removed."
      exit 0
    fi
    # If no arguments provided or not matched, show interactive menu
    echo -e "Auto-cleanup service status: ${b}${SERVICE_STATUS}${n}\n"
    list_shortcuts
    # Ask the user what they want to do
    OPTION=$(ugum choose "Remove All Shortcuts Now" "Enable Auto-Cleanup" "Disable Auto-Cleanup" "Exit")
    case "$OPTION" in
      "Remove All Shortcuts Now")
      remove_all_shortcuts
      ;;
      "Enable Auto-Cleanup")
      systemctl --user enable --now "$SERVICE_NAME"
      echo -e "\n${green}${b}Auto-cleanup enabled.${n} Steam game shortcuts will be automatically removed at login."
      ;;
      "Disable Auto-Cleanup")
      systemctl --user disable --now "$SERVICE_NAME" 2>/dev/null || true
      echo -e "\n${red}${b}Auto-cleanup disabled.${n} Steam game shortcuts will no longer be automatically removed."
      ;;
      "Exit")
      echo "No changes were made."
      ;;
      *)
      echo "Invalid choice. Exiting without changes."
      ;;
    esac

# Select the HDMI-CEC implementation. dGPU mode keeps the libcec/cec-ctl event services for external adapters. Native mode uses Valve's cecd backend for devices with native kernel CEC.
cec-mode ACTION="":
    #!/usr/bin/bash
    source /usr/lib/ujust/ujust.sh

    CONFIG_FILE="/etc/default/cec-control"
    CECD_NATIVE_CONFIG="$HOME/.config/cecd/config.d/98-bazzite-cec-mode.toml"
    DGPU_UNITS=(cec-onboot.service cec-onsleep.service cec-onpoweroff.service)
    NATIVE_UNITS=(cecd.service steamos-manager-configure-cecd.service)
    INPUTATTACH_UNITS=(pulse8-cec-inputattach@.service rainshadow-cec-inputattach@.service)

    set_cec_mode() {
      local mode="$1"
      if [[ -f "$CONFIG_FILE" ]] && grep -q '^CEC_MODE=' "$CONFIG_FILE"; then
        sudo sed -i "s/^CEC_MODE=.*/CEC_MODE=$mode/" "$CONFIG_FILE"
      else
        echo "CEC_MODE=$mode" | sudo tee -a "$CONFIG_FILE" > /dev/null
      fi
    }

    write_cecd_native_config() {
      mkdir -p "$(dirname "$CECD_NATIVE_CONFIG")"
      printf '%s\n' \
        '# Bazzite CEC Native mode defaults.' \
        '# SteamOS Manager writes wake_tv/uinput state to 99-steamos-manager.toml.' \
        '# Keep suspend_tv here because SteamOS Manager does not currently expose it.' \
        'logical_address = "playback"' \
        'suspend_tv = true' \
        'allow_standby = false' \
        > "$CECD_NATIVE_CONFIG"
    }

    remove_cecd_native_config() {
      rm -f "$CECD_NATIVE_CONFIG"
    }

    has_user_unit() {
      systemctl --user list-unit-files "$1" --no-legend 2>/dev/null | grep -q "^$1"
    }

    is_enabled() {
      systemctl is-enabled "$1" >/dev/null 2>&1
    }

    user_is_enabled() {
      systemctl --user is-enabled "$1" >/dev/null 2>&1
    }

    get_status_token() {
      if user_is_enabled cecd.service; then
        echo "native"
      elif is_enabled cec-onboot.service || is_enabled cec-onsleep.service || is_enabled cec-onpoweroff.service; then
        echo "dgpu"
      else
        echo "disabled"
      fi
    }

    print_status() {
      case "$(get_status_token)" in
        native)
          echo "Native"
          ;;
        dgpu)
          echo "dGPU"
          ;;
        *)
          echo "Disabled"
          ;;
      esac
    }

    enable_dgpu_mode() {
      sudo -v || exit 1
      echo "Switching HDMI-CEC to dGPU mode..."
      systemctl --user disable --now "${NATIVE_UNITS[@]}" >/dev/null 2>&1 || true
      systemctl --user mask "${NATIVE_UNITS[@]}" >/dev/null 2>&1 || true
      sudo systemctl stop 'pulse8-cec-inputattach@*.service' 'rainshadow-cec-inputattach@*.service' >/dev/null 2>&1 || true
      sudo systemctl mask "${INPUTATTACH_UNITS[@]}" >/dev/null 2>&1 || true
      remove_cecd_native_config
      set_cec_mode dgpu
      sudo systemctl unmask "${DGPU_UNITS[@]}" >/dev/null 2>&1 || true
      sudo systemctl daemon-reload
      sudo systemctl enable "${DGPU_UNITS[@]}"
      sudo systemctl start cec-onboot.service || true
      echo -e "HDMI-CEC is now using ${green}${bold}dGPU mode${normal}."
      echo "This uses /usr/bin/cec-control with libcec or cec-ctl for external/dGPU CEC adapters."
    }

    enable_native_mode() {
      if ! command -v cecd >/dev/null 2>&1; then
        echo -e "${red}${bold}Error:${normal} /usr/bin/cecd was not found."
        echo "Native mode requires Valve's linux-cec/cecd binary package. Leaving the current CEC mode unchanged."
        exit 1
      fi
      if ! has_user_unit cecd.service; then
        echo -e "${red}${bold}Error:${normal} cecd.service was not found."
        echo "Native mode requires the cecd user service. Leaving the current CEC mode unchanged."
        exit 1
      fi

      sudo -v || exit 1
      echo "Switching HDMI-CEC to Native mode..."
      write_cecd_native_config
      set_cec_mode native
      sudo systemctl disable --now "${DGPU_UNITS[@]}" >/dev/null 2>&1 || true
      sudo systemctl mask "${DGPU_UNITS[@]}" >/dev/null 2>&1 || true
      sudo systemctl unmask "${INPUTATTACH_UNITS[@]}" >/dev/null 2>&1 || true
      sudo udevadm control --reload-rules >/dev/null 2>&1 || true
      sudo udevadm trigger --subsystem-match=tty --action=add >/dev/null 2>&1 || true
      systemctl --user daemon-reload
      systemctl --user unmask "${NATIVE_UNITS[@]}" >/dev/null 2>&1 || true
      systemctl --user enable "${NATIVE_UNITS[@]}" >/dev/null 2>&1 || true
      systemctl --user start --no-block cecd.service
      timeout 15 steamosctl set-hdmi-cec-state control-and-wake >/dev/null 2>&1 || true
      echo -e "HDMI-CEC is now using ${green}${bold}Native mode${normal}."
      echo "This uses Valve's linux-cec/cecd backend for native kernel CEC devices."
    }

    OPTION="{{ ACTION }}"

    if [ "$OPTION" == "help" ]; then
      echo "Usage: ujust cec-mode <option>"
      echo "  status   Print dgpu, native, or disabled"
      echo "  dgpu     Use restored cec-control services for dGPU/external CEC adapters"
      echo "  native   Use Valve linux-cec/cecd through SteamOS Manager"
      exit 0
    elif [ "$OPTION" == "status" ]; then
      get_status_token
      exit $?
    elif [ -z "$OPTION" ]; then
      echo -e "${bold}CEC Mode:${normal} $(print_status)"
      echo ""
      echo "dGPU mode uses the restored cec-control services for external adapters and dGPU paths."
      echo "Native mode uses Valve's linux-cec/cecd backend through SteamOS Manager."
      echo "Only one mode should be active at a time."
      echo ""
      OPTION=$(ugum choose "dGPU" "Native" "Exit without saving")
    fi

    case "$OPTION" in
      dGPU|dgpu|legacy|Legacy)
        enable_dgpu_mode
        ;;
      Native|native|cecd|CECD)
        enable_native_mode
        ;;
      "Exit without saving"|*)
        echo "No changes made."
        ;;
    esac

# Manage CEC_ONSLEEP_STANDBY - Controls whether TV goes to standby when system sleeps. Options: status | enable | disable
cec-sleep ACTION="":
    #!/usr/bin/bash
    source /usr/lib/ujust/ujust.sh
    CONFIG_FILE="/etc/default/cec-control"
    CECD_NATIVE_CONFIG="$HOME/.config/cecd/config.d/98-bazzite-cec-mode.toml"

    get_cec_mode() {
      grep '^CEC_MODE=' "$CONFIG_FILE" 2>/dev/null | cut -d= -f2
    }

    get_native_suspend_tv() {
      local current_value="false"
      if grep -q '^suspend_tv[[:space:]]*=' "$CECD_NATIVE_CONFIG" 2>/dev/null; then
        current_value=$(grep '^suspend_tv[[:space:]]*=' "$CECD_NATIVE_CONFIG" | tail -n1 | cut -d= -f2 | tr -d '[:space:]')
      fi
      echo "$current_value"
    }

    set_native_suspend_tv() {
      local value="$1"
      mkdir -p "$(dirname "$CECD_NATIVE_CONFIG")"
      if [[ ! -f "$CECD_NATIVE_CONFIG" ]]; then
        printf '%s\n' \
          '# Bazzite CEC Native mode defaults.' \
          '# SteamOS Manager writes wake_tv/uinput state to 99-steamos-manager.toml.' \
          '# Keep suspend_tv here because SteamOS Manager does not currently expose it.' \
          'logical_address = "playback"' \
          'allow_standby = false' \
          > "$CECD_NATIVE_CONFIG"
      fi
      if grep -q '^suspend_tv[[:space:]]*=' "$CECD_NATIVE_CONFIG"; then
        sed -i "s/^suspend_tv[[:space:]]*=.*/suspend_tv = $value/" "$CECD_NATIVE_CONFIG"
      else
        echo "suspend_tv = $value" >> "$CECD_NATIVE_CONFIG"
      fi
      systemctl --user kill -s HUP cecd.service >/dev/null 2>&1 || true
    }

    get_status_token() {
      local current_value="false"
      if [[ "$(get_cec_mode)" == "native" ]]; then
        current_value=$(get_native_suspend_tv)
      elif grep -q '^CEC_ONSLEEP_STANDBY=' "$CONFIG_FILE" 2>/dev/null; then
        current_value=$(grep '^CEC_ONSLEEP_STANDBY=' "$CONFIG_FILE" | cut -d= -f2)
      fi
      if [[ "$current_value" == "true" ]]; then
        echo "enable"
      else
        echo "disable"
      fi
    }
    get_current_status() {
      if [[ "$(get_status_token)" == "enable" ]]; then
        echo "Enabled"
      else
        echo "Disabled"
      fi
    }

    # Check if config file exists
    if [[ ! -f "$CONFIG_FILE" ]]; then
      echo -e "${red}${bold}Error:${normal} CEC config file not found at $CONFIG_FILE"
      echo "CEC control may not be installed or configured on this system."
      exit 1
    fi

    OPTION="{{ ACTION }}"

    if [ "$OPTION" == "help" ]; then
      echo "Usage: ujust cec-sleep <option>"
      echo "  <option>: Specify the option to skip the interactive prompt"
      echo "  Use 'enable' to make TV standby when system sleeps"
      echo "  Use 'disable' to prevent TV standby when system sleeps"
      exit 0
    elif [ "$OPTION" == "status" ]; then
      get_status_token
      exit $?
    elif [ -z "$OPTION" ]; then
      echo -e "${bold}CEC On-Sleep Standby:${normal} $(get_current_status)"
      echo ""
      echo "When enabled, your TV will go to standby when the system sleeps."
      echo "When disabled, your TV will remain on when the system sleeps."
      echo ""
      OPTION=$(ugum choose "Enable" "Disable" "Exit without saving")
    fi

    case "$OPTION" in
      Enable|enable)
        echo "Enabling CEC on-sleep standby..."
        if [[ "$(get_cec_mode)" == "native" ]]; then
          set_native_suspend_tv true
        elif grep -q '^CEC_ONSLEEP_STANDBY=' "$CONFIG_FILE"; then
          sudo sed -i 's/^CEC_ONSLEEP_STANDBY=.*/CEC_ONSLEEP_STANDBY=true/' "$CONFIG_FILE"
        else
          echo 'CEC_ONSLEEP_STANDBY=true' | sudo tee -a "$CONFIG_FILE" > /dev/null
        fi
        echo -e "CEC on-sleep standby is now ${green}${bold}Enabled${normal}."
        ;;
      Disable|disable)
        echo "Disabling CEC on-sleep standby..."
        if [[ "$(get_cec_mode)" == "native" ]]; then
          set_native_suspend_tv false
        elif grep -q '^CEC_ONSLEEP_STANDBY=' "$CONFIG_FILE"; then
          sudo sed -i 's/^CEC_ONSLEEP_STANDBY=.*/CEC_ONSLEEP_STANDBY=false/' "$CONFIG_FILE"
        else
          echo 'CEC_ONSLEEP_STANDBY=false' | sudo tee -a "$CONFIG_FILE" > /dev/null
        fi
        echo -e "CEC on-sleep standby is now ${red}${bold}Disabled${normal}."
        ;;
      "Exit without saving"|*)
        echo "No changes made."
        ;;
    esac

# Manage Intel Ethernet fix (Disables ASPM and sets PCIe policy to Performance). Options: status | enable | disable
[group("network")]
manage-intel-ethernet ACTION="":
    #!/usr/bin/env bash
    # 1. Capture current state
    CURRENT_KARGS=$(rpm-ostree kargs)
    get_status_token() {
        if echo "$CURRENT_KARGS" | grep -q "pcie_aspm.policy=performance" && echo "$CURRENT_KARGS" | grep -q "pcie_aspm=off"; then
            echo "enable"
        else
            echo "disable"
        fi
    }
    get_current_status() {
        if [[ "$(get_status_token)" == "enable" ]]; then
            echo "Disable ASPM & Set Performance Policy"
        else
            echo "Defaults"
        fi
    }
    OPTION="{{ ACTION }}"
    if [ "$OPTION" == "help" ]; then
        echo "Usage: ujust manage-intel-ethernet <option>"
        echo "  <option>: Specify the option to skip the interactive prompt"
        echo "  Use 'enable' to apply the Intel Ethernet stability fix"
        echo "  Use 'disable' to restore Intel Ethernet defaults"
        echo "  Use 'status' to print the current fix state"
        exit 0
    elif [ "$OPTION" == "status" ]; then
        get_status_token
        exit 0
    fi
    echo -e "This script manages a stability fix for Intel I225-V and I226-V Ethernet controllers."
    echo -e "It disables PCIe Active State Power Management (ASPM) and sets the PCIe policy to performance to prevent hardware hangs, failed register reads, and total connection drops."
    echo -e "\nCurrent setting: $(get_current_status)\n"
    if [ -z "$OPTION" ]; then
        OPTION=$(gum choose "Disable ASPM & Performance Policy" "Restore Defaults" "Exit without changes")
    fi

    case "$OPTION" in
      "Disable ASPM & Performance Policy"|enable)
        if ! lspci | grep -Ei "I225|I226|I221|I222" > /dev/null; then
             gum style --foreground 196 "Error: No compatible Intel NIC detected."
             exit 0
        fi

        # 2. Only run rpm-ostree if the fix is actually missing
        if echo "$CURRENT_KARGS" | grep -q "pcie_aspm.policy=performance" && echo "$CURRENT_KARGS" | grep -q "pcie_aspm=off"; then
            gum style --foreground 212 "Notice: Fixes are already applied in kargs."
        else
            echo "Applying Intel Ethernet stability fixes..."
            # Added deletion of the old ignored EEE arg and appended the new policy
            rpm-ostree kargs --delete='igc.EEE=0' --append-if-missing='pcie_aspm=off' --append-if-missing='pcie_aspm.policy=performance' 2>/dev/null || true
            echo "Done! Please reboot to apply changes."
        fi
        ;;
      "Restore Defaults"|disable)
        if ! echo "$CURRENT_KARGS" | grep -q "pcie_aspm=off"; then
            gum style --foreground 117 "Notice: System is already at defaults."
        else
            echo "Restoring Intel Ethernet defaults..."
            rpm-ostree kargs --delete='igc.EEE=0' --delete='pcie_aspm=off' --delete='pcie_aspm.policy=performance' 2>/dev/null || true
            echo "Defaults restored. Please reboot."
        fi
        ;;
      "Exit without changes"|*)
        echo "No changes made."
        ;;
    esac

# Manage PCIe Power Management fix. Options: status | enable | disable
[group("hardware")]
manage-pcie-power ACTION="":
    #!/usr/bin/env bash
    CURRENT_KARGS=$(rpm-ostree kargs)
    get_status_token() {
        if echo "$CURRENT_KARGS" | grep -q "pcie_port_pm=off"; then
            echo "enable"
        else
            echo "disable"
        fi
    }
    get_current_status() {
        if [[ "$(get_status_token)" == "enable" ]]; then
            echo "Disable PCIe Port PM"
        else
            echo "Defaults"
        fi
    }
    OPTION="{{ ACTION }}"
    if [ "$OPTION" == "help" ]; then
        echo "Usage: ujust manage-pcie-power <option>"
        echo "  <option>: Specify the option to skip the interactive prompt"
        echo "  Use 'enable' to disable PCIe Port Power Management"
        echo "  Use 'disable' to restore PCIe Port Power Management defaults"
        echo "  Use 'status' to print the current fix state"
        exit 0
    elif [ "$OPTION" == "status" ]; then
        get_status_token
        exit 0
    fi
    echo -e "This script manages PCIe Port Power Management for maximum hardware stability."
    echo -e "Disabling PCIe Port Power Management prevents the PCIe bus from entering low-power states that can cause micro-stuttering in games, latency spikes for NVMe drives, or wake-from-sleep issues on modern AMD Ryzen systems."
    echo -e "Recommended for users seeking the lowest possible system latency."
    echo -e "\nCurrent setting: $(get_current_status)\n"
    if [ -z "$OPTION" ]; then
        OPTION=$(gum choose "Disable PCIe Port PM" "Restore Defaults" "Exit without changes")
    fi

    case "$OPTION" in
      "Disable PCIe Port PM"|enable)
        if echo "$CURRENT_KARGS" | grep -q "pcie_port_pm=off"; then
            gum style --foreground 212 "Notice: PCIe Port PM fix is already applied."
        else
            echo "Disabling PCIe Port Power Management..."
            rpm-ostree kargs --append-if-missing='pcie_port_pm=off'
            echo "Done! Please reboot to apply changes."
        fi
        ;;
      "Restore Defaults"|disable)
        if ! echo "$CURRENT_KARGS" | grep -q "pcie_port_pm=off"; then
            gum style --foreground 117 "Notice: System is already at defaults."
        else
            echo "Restoring PCIe Port Power Management defaults..."
            rpm-ostree kargs --delete='pcie_port_pm=off' 2>/dev/null || true
            echo "Defaults restored. Please reboot."
        fi
        ;;
      "Exit without changes"|*)
        echo "No changes made."
        ;;
    esac

# Install an appimage file from a local file or URL
_install_appimage_file $APPIMAGE_SRC $filename="":
    #!/usr/bin/bash
    set -eo pipefail
    DOWNLOAD_DIR="{{ cache_directory() }}/ujust/appimages"
    mkdir -p "$DOWNLOAD_DIR"
    trap "rm -rf $DOWNLOAD_DIR" EXIT

    appimage_file="$DOWNLOAD_DIR/${filename:-${APPIMAGE_SRC##*/}}"

    if ! grep -q 'it.mijorus.gearlever' < <(flatpak list --columns application); then
        flatpak install --system -y flathub it.mijorus.gearlever <&-
    fi
    if [[ $APPIMAGE_SRC =~ ^https?:// ]]; then
        echo "Downloading $APPIMAGE_SRC to $appimage_file"
        wget -nv "$APPIMAGE_SRC" -O "$appimage_file" && echo "Download complete"
    else
        cp "$APPIMAGE_SRC" "$appimage_file"
    fi
    chmod +x "$appimage_file"
    echo "Click {{ BOLD }}Unlock{{ NORMAL }} then {{ BLUE + BOLD }}Move to the app menu{{ NORMAL }} and close window to finish installation."
    sleep 3
    LC_ALL=C flatpak run it.mijorus.gearlever "$appimage_file" <&-

# Enable Terra repositories
_enable_terra:
    #!/usr/bin/bash
    sudo dnf5 config-manager enable terra
    sudo dnf5 config-manager enable terra-extras

# Install Amethyst Mod Manager, a powerful MO2-like mod manager which supports many games. Options: status | install | install-beta | add-to-steam | uninstall
[group("apps")]
install-amethyst-mod-manager ACTION="":
    #!/usr/bin/env bash
    set -eo pipefail
    source /usr/lib/ujust/ujust.sh

    AMM_SHORTCUT="${XDG_DATA_HOME:-$HOME/.local/share}/flatpak/exports/share/applications/io.github.Amethyst.ModManager.desktop"

    get_status_token() {
        if [[ -f "$AMM_SHORTCUT" ]]; then
            echo "install"
        else
            echo "uninstall"
        fi
    }

    get_current_status() {
        if [[ "$(get_status_token)" == "install" ]]; then
            echo "Installed"
        else
            echo "Not Installed"
        fi
    }

    install_amm_stable() {
        echo "Installing Amethyst Mod Manager..."
        flatpak remote-add --if-not-exists --user modmanager-origin https://chrisdkn.github.io/Amethyst-Mod-Manager/amethyst.flatpakrepo
        flatpak install -y --user modmanager-origin io.github.Amethyst.ModManager/x86_64/stable
    }

    install_amm_beta() {
        echo "Installing Amethyst Mod Manager (Beta)..."
        flatpak remote-add --if-not-exists --user modmanager-origin https://chrisdkn.github.io/Amethyst-Mod-Manager/amethyst.flatpakrepo
        flatpak install -y --user modmanager-origin io.github.Amethyst.ModManager/x86_64/beta
    }

    add_amm_to_steam() {
        echo "Adding Amethyst Mod Manager to your Steam library..."
        /usr/bin/steamos-add-to-steam "$AMM_SHORTCUT"
        echo "AMM has been added to your Steam library and can be launched in Gaming Mode."
    }

    uninstall_amm() {
        echo "Uninstalling Amethyst Mod Manager..."
        flatpak uninstall -y --user io.github.Amethyst.ModManager/x86_64/beta io.github.Amethyst.ModManager/x86_64/stable || true
        flatpak remote-delete --user modmanager-origin
    }

    OPTION="{{ ACTION }}"
        if [[ "$OPTION" == "help" ]]; then
            echo "Usage: ujust install-amethyst-mod-manager <option>"
            echo "  <option>: Specify the quick option to skip the prompt"
            echo "  Use 'status' to print the current portal token"
            echo "  Use 'install' to install or switch to Amethyst Mod Manager Stable"
            echo "  Use 'install-beta' to install or switch to AMM Beta"
            echo "  Use 'add-to-steam' to make the app available in Gaming Mode"
            echo "  Use 'uninstall' to uninstall AMM"
            exit 0
        elif [[ "$OPTION" == "status" ]]; then
            get_status_token
            exit 0
        elif [[ "$OPTION" == "install" ]]; then
            install_amm_stable
            exit 0
        elif [[ "$OPTION" == "install-beta" ]]; then
            install_amm_beta
            exit 0
        elif [[ "$OPTION" == "add-to-steam" ]]; then
            add_amm_to_steam
            exit 0
        elif [[ "$OPTION" == "uninstall" ]]; then
            uninstall_amm
            exit 0
        elif [[ -z "$OPTION" ]]; then
            current_status=$(get_current_status)
            echo "${bold}Amethyst Mod Manager${normal}"
            echo "Current status: $current_status"
            OPTION=$(ugum choose "Install" "Install (Beta)" "Add to Steam library" "Uninstall" "Exit without changes")
            case "$OPTION" in
                "Install")
                    install_amm_stable
                    ;;
                "Install (Beta)")
                    install_amm_beta
                    ;;
                "Add to Steam library")
                    add_amm_to_steam
                    ;;
                "Uninstall")
                    uninstall_amm
                    ;;
                *)
                    echo "No changes made."
                    ;;
            esac
            exit 0
        fi

# Manage CoolerControl for viewing sensors and creating fan and pump profiles. Options: status | install | uninstall
[group("apps")]
install-coolercontrol ACTION="":
    #!/usr/bin/env bash
    set -eo pipefail
    source /usr/lib/ujust/ujust.sh

    QUADLET=/etc/containers/systemd/coolercontrol.container
    IMAGE=docker.io/coolercontrol/coolercontrold:latest
    DESKTOP_DIR="${XDG_DATA_HOME:-$HOME/.local/share}/applications"
    DESKTOP_FILE="$DESKTOP_DIR/org.coolercontrol.CoolerControl.desktop"
    ICON_DIR="${XDG_DATA_HOME:-$HOME/.local/share}/icons/hicolor/scalable/apps"
    ICON_FILE="$ICON_DIR/coolercontrol-web.svg"

    get_status_token() {
        if [[ -f "$QUADLET" ]]; then
            echo "install"
        else
            echo "uninstall"
        fi
    }

    get_current_status() {
        if [[ "$(get_status_token)" == "install" ]]; then
            echo "Installed"
        else
            echo "Not Installed"
        fi
    }

    cleanup_layered_coolercontrol() {
        local deployment service_state pkg
        local -a packages=()
        deployment=$(rpm-ostree status --json)
        # The default deployment includes pending installs and removals.
        deployment=$(jq -e '.deployments[0] | .["requested-packages"] // .packages' <<< "$deployment")
        service_state=$(systemctl show --property=LoadState --value coolercontrold.service)
        if [[ "$service_state" != "not-found" ]]; then
            sudo systemctl disable --now coolercontrold.service
        fi

        for pkg in liquidctl coolercontrol; do
            if jq -e --arg pkg "$pkg" 'index($pkg) != null' <<< "$deployment" > /dev/null; then
                packages+=("$pkg")
            fi
        done

        if [ ${#packages[@]} -gt 0 ]; then
            echo "Uninstalling: ${packages[*]}"
            rpm-ostree uninstall -y "${packages[@]}"
            echo 'RPM layers removed from the next deployment; reboot to finish removing the native packages.'
        fi
    }

    install_coolercontrol() {
        cleanup_layered_coolercontrol

        local podman_args="--privileged"
        if command -v nvidia-smi > /dev/null; then
            podman_args+=" --device=nvidia.com/gpu=all"
        fi

        sudo podman pull "$IMAGE"
        sudo mkdir -p /etc/coolercontrol /var/lib/coolercontrol/plugins /etc/containers/systemd
        sudo tee "$QUADLET" > /dev/null <<EOF
    [Unit]
    Description=CoolerControl Container
    Wants=network-online.target
    After=network-online.target

    [Container]
    Image=$IMAGE
    ContainerName=coolercontrold
    PublishPort=127.0.0.1:11987:11987
    Volume=/etc/coolercontrol:/etc/coolercontrol
    Volume=/var/lib/coolercontrol:/var/lib/coolercontrol
    Volume=/etc/localtime:/etc/localtime

    # make dbus sleep listener work
    Volume=/var/run/dbus/system_bus_socket:/var/run/dbus/system_bus_socket
    Environment=CC_DBUS=ON

    PodmanArgs=$podman_args
    AutoUpdate=registry

    [Service]
    Restart=always
    TimeoutStartSec=900

    [Install]
    WantedBy=multi-user.target
    EOF
        sudo systemctl daemon-reload
        sudo systemctl restart coolercontrol.service
        mkdir -p "$DESKTOP_DIR" "$ICON_DIR"
        curl -fsSL --remove-on-error \
            https://raw.githubusercontent.com/codifryed/coolercontrol/40c9d78888c3eebf40e136d759cd7206af70c724/packaging/metadata/org.coolercontrol.CoolerControl.svg \
            -o "$ICON_FILE"
        cat > "$DESKTOP_FILE" <<EOF
    [Desktop Entry]
    Type=Application
    Name=CoolerControl Web UI
    Comment=Monitor sensors and configure fan and pump profiles
    Exec=xdg-open http://localhost:11987/
    Icon=$ICON_FILE
    Terminal=false
    Categories=System;Monitor;
    EOF
        rm -f "$DESKTOP_DIR/coolercontrol-web.desktop"
        echo 'Added CoolerControl Web UI to the application menu.'
        echo 'CoolerControl is available at http://localhost:11987/'
        echo 'The container runs privileged for hardware access. See https://docs.coolercontrol.org/installation/docker.html#device-access to restrict access.'
    }

    uninstall_coolercontrol() {
        cleanup_layered_coolercontrol

        if [[ -f "$QUADLET" ]]; then
            sudo systemctl stop coolercontrol.service
            sudo rm -f "$QUADLET"
            sudo systemctl daemon-reload
        fi
        sudo podman rm -f --ignore coolercontrold
        sudo podman image rm --ignore "$IMAGE"
        rm -f "$DESKTOP_FILE" "$DESKTOP_DIR/coolercontrol-web.desktop" "$ICON_FILE"
        echo 'CoolerControl uninstalled. Configuration is preserved in /etc/coolercontrol.'
    }

    OPTION="{{ ACTION }}"
    if [[ "$OPTION" == "help" ]]; then
        echo "Usage: ujust install-coolercontrol <option>"
        echo "  <option>: Specify the quick option to skip the prompt"
        echo "  Use 'status' to print the current portal token"
        echo "  Use 'install' to install CoolerControl"
        echo "  Use 'uninstall' to uninstall CoolerControl"
        exit 0
    elif [[ "$OPTION" == "status" ]]; then
        get_status_token
        exit 0
    elif [[ "$OPTION" == "install" ]]; then
        install_coolercontrol
        exit 0
    elif [[ "$OPTION" == "uninstall" ]]; then
        uninstall_coolercontrol
        exit 0
    elif [[ -z "$OPTION" ]]; then
        current_status=$(get_current_status)
        echo "${bold}CoolerControl${normal}"
        echo "Current status: $current_status"
        OPTION=$(ugum choose "Install" "Uninstall" "Exit without changes")
        case "$OPTION" in
            "Install")
                install_coolercontrol
                ;;
            "Uninstall")
                uninstall_coolercontrol
                ;;
            *)
                echo "No changes made."
                ;;
        esac
        exit 0
    fi

# Manage DisplayLink, needed for some laptop docks to output video. Options: status | install | uninstall
[group("apps")]
install-displaylink ACTION="":
    #!/usr/bin/env bash
    set -eo pipefail
    source /usr/lib/ujust/ujust.sh

    layered_package() {
        local pkg="$1"
        rpm-ostree status --json | jq -e ".deployments[] | select(.booted == true) | .packages | index(\"$pkg\")" > /dev/null
    }

    get_status_token() {
        if layered_package displaylink; then
            echo "install"
        else
            echo "uninstall"
        fi
    }

    get_current_status() {
        if [[ "$(get_status_token)" == "install" ]]; then
            echo "Installed"
        else
            echo "Not Installed"
        fi
    }

    install_displaylink() {
        echo '{{ YELLOW }}This recipe will proceed to {{ BOLD }}layer{{ NORMAL }} {{ YELLOW }}DisplayLink{{ NORMAL }}.'
        echo '{{ YELLOW }}If updates start to fail, please use "{{ BOLD }}rpm-ostree reset{{ NORMAL }}"'
        echo '{{ YELLOW }}See https://docs.bazzite.gg/Installing_and_Managing_Software/rpm-ostree/#major-caveats-using-rpm-ostree{{ NORMAL }}'

        packages=()
        for pkg in displaylink; do
            if layered_package "$pkg"; then
                echo "$pkg is already layered, skipping."
            else
                packages+=("$pkg")
            fi
        done

        if [ ${#packages[@]} -gt 0 ]; then
            repo_path="/etc/yum.repos.d/negativo17-fedora-multimedia.repo"

            if ( ! grep -q "enabled=0" "$repo_path" ); then  # if not matches found
                echo 'Negativo17 Multimedia Repository is already enabled, skipping.'
            else
                echo 'Enabling Negativo17 Multimedia Repository.'
                sudo sed -i 's@enabled=0@enabled=1@g' "$repo_path"
            fi

            echo "Installing: ${packages[*]}"
            rpm-ostree install -y "${packages[@]}"
            echo 'Complete, please reboot to apply changes.'
        else
            echo "No changes were made."
        fi
    }

    uninstall_displaylink() {
        if layered_package displaylink; then
            echo "Uninstalling: displaylink"
            rpm-ostree uninstall -y displaylink
            echo 'Complete, please reboot to apply changes.'
        else
            echo "DisplayLink is not layered."
        fi
    }

    OPTION="{{ ACTION }}"
    if [[ "$OPTION" == "help" ]]; then
        echo "Usage: ujust install-displaylink <option>"
        echo "  <option>: Specify the quick option to skip the prompt"
        echo "  Use 'status' to print the current portal token"
        echo "  Use 'install' to install DisplayLink"
        echo "  Use 'uninstall' to uninstall DisplayLink"
        exit 0
    elif [[ "$OPTION" == "status" ]]; then
        get_status_token
        exit 0
    elif [[ "$OPTION" == "install" ]]; then
        install_displaylink
        exit 0
    elif [[ "$OPTION" == "uninstall" ]]; then
        uninstall_displaylink
        exit 0
    elif [[ -z "$OPTION" ]]; then
        current_status=$(get_current_status)
        echo "${bold}DisplayLink${normal}"
        echo "Current status: $current_status"
        OPTION=$(ugum choose "Install" "Uninstall" "Exit without changes")
        case "$OPTION" in
            "Install")
                install_displaylink
                ;;
            "Uninstall")
                uninstall_displaylink
                ;;
            *)
                echo "No changes made."
                ;;
        esac
        exit 0
    fi

# Install asusctl and ROG Control Center, ASUS ROG hardware managing tools. Options: status | install | uninstall
[group("hardware")]
asus ACTION="":
    #!/usr/bin/env bash
    set -euo pipefail

    if [[ $(id -u) -eq 0 ]]; then
        echo >&2 "ERROR: Do not run this with sudo"
        exit 1
    fi

    source /usr/lib/ujust/ujust.sh

    # Ensure Homebrew is available in non-interactive shells
    if ! command -v brew >/dev/null 2>&1 && [ -x /home/linuxbrew/.linuxbrew/bin/brew ]; then
        eval "$(/home/linuxbrew/.linuxbrew/bin/brew shellenv)"
    fi

    brew_package() {
        local pkg="$1"
        [[ -d /home/linuxbrew/.linuxbrew/Caskroom/$pkg ]]
    }

    layered_package() {
        local pkg="$1"
        rpm-ostree status --json | jq -e ".deployments[] | select(.booted == true) | .packages | index(\"$pkg\")" > /dev/null
    }

    get_status_token() {
        if brew_package asusctl-linux && brew_package rog-control-center-linux; then
            echo "install"
        else
            echo "uninstall"
        fi
    }

    get_current_status() {
        if brew_package asusctl-linux && brew_package rog-control-center-linux; then
            echo "{{ BOLD }}{{ GREEN }}Installed{{ NORMAL }}"
        elif brew_package asusctl-linux || brew_package rog-control-center-linux; then
            echo "{{ BOLD }}{{ YELLOW }}Partially Installed{{ NORMAL }}"
        elif layered_package asusctl || layered_package asusctl-rog-gui || layered_package rog-control-center; then
            echo "{{ YELLOW }}Installed (layered){{ NORMAL }}"
        else
            echo "{{ RED }}Not Installed{{ NORMAL }}"
        fi
    }

    install_asus_tools() {
        layered_packages=()
        for pkg in asusctl asusctl-rog-gui rog-control-center; do
            if layered_package "$pkg"; then
                layered_packages+=("$pkg")
            fi
        done

        if [ ${#layered_packages[@]} -gt 0 ]; then
            local REPLY
            echo "This script installs Brew casks from Universal Blue's tap used to manage ASUS"
            echo "ROG hardware, but it appears your system already has {{ BOLD }}layered {{ NORMAL }}packages."
            echo "{{ BOLD }}Layered packages: {{ NORMAL }}${layered_packages[*]}"
            while true; do
                read -r -p "Proceed to remove these layers first? {{ YELLOW }}(Y/n){{ NORMAL }} " REPLY || exit 1
                if [[ ! $REPLY || $REPLY == "Y" || $REPLY == "y" ]]; then
                    systemctl --user disable --now asusd-user.service 2>/dev/null || true
                    sudo systemctl disable --now asusd.service asus-shutdown.service 2>/dev/null || true
                    sudo udevadm control --reload
                    sudo udevadm trigger
                    rpm-ostree uninstall -y "${layered_packages[*]}"
                    echo 'Complete, please reboot to apply changes.'
                    exit 0
                elif [[ $REPLY == "N" || $REPLY == "n" ]]; then
                    echo 'Cancelled.'
                    exit 1
                fi
            done
        fi

        brew_packages=()
        for pkg in asusctl-linux rog-control-center-linux; do
            if brew_package "$pkg"; then
                echo "$pkg is already installed, skipping."
            else
                brew_packages+=("$pkg")
            fi
        done

        if [ ${#brew_packages[@]} -gt 0 ]; then
            brew trust ublue-os/tap 
            brew tap ublue-os/tap
            echo "Installing: ${brew_packages[*]}"
            sudo -v || exit 1
            env -u SUDO_ASKPASS brew install --cask "${brew_packages[@]}"
            sudo systemctl daemon-reload
            sudo systemctl enable --now asusd.service asus-shutdown.service
            sudo udevadm control --reload
            sudo udevadm trigger
            systemctl --user daemon-reload
            systemctl --user disable --now asusd-user.service
            echo 'Complete, all required services are enabled.'
        else
            echo "No changes were made."
        fi
    }

    uninstall_asus_tools() {
        brew_packages=()
        layered_packages=()
        for pkg in asusctl-linux rog-control-center-linux; do
            if brew_package "$pkg"; then
                brew_packages+=("$pkg")
            fi
        done

        for pkg in asusctl asusctl-rog-gui rog-control-center; do
            if layered_package "$pkg"; then
                layered_packages+=("$pkg")
            fi
        done

        if [ ${#brew_packages[@]} -gt 0 ]; then
            systemctl --user disable --now asusd-user.service 2>/dev/null || true
            sudo systemctl disable --now asusd.service asus-shutdown.service 2>/dev/null || true
            sudo udevadm control --reload
            sudo udevadm trigger
            echo "Uninstalling: ${brew_packages[*]}"
            sudo -v || exit 1
            env -u SUDO_ASKPASS brew remove "${brew_packages[@]}"
            echo 'Complete.'
        elif [ ${#layered_packages[@]} -gt 0 ]; then
            systemctl --user disable --now asusd-user.service 2>/dev/null || true
            sudo systemctl disable --now asusd.service asus-shutdown.service 2>/dev/null || true
            sudo udevadm control --reload
            sudo udevadm trigger
            echo "Uninstalling: ${layered_packages[*]}"
            rpm-ostree uninstall -y "${layered_packages[*]}"
            echo 'Complete, please reboot to apply changes.'
        else
            echo "ASUS ROG utilities are not installed."
        fi
    }

    OPTION="{{ ACTION }}"
    if [[ "$OPTION" == "help" ]]; then
        echo "Usage: ujust asus <option>"
        echo "  <option>: Specify the quick option to skip the prompt"
        echo "  Use 'status' to print the current portal token"
        echo "  Use 'install' to install asusctl and ROG Control Center"
        echo "  Use 'uninstall' to uninstall asusctl and ROG Control Center"
        exit 0
    elif [[ "$OPTION" == "status" ]]; then
        get_status_token
        exit 0
    elif [[ "$OPTION" == "install" ]]; then
        install_asus_tools
        exit 0
    elif [[ "$OPTION" == "uninstall" ]]; then
        uninstall_asus_tools
        exit 0
    elif [[ -z "$OPTION" ]]; then
        current_status=$(get_current_status)
        echo "${bold}ASUS ROG hardware managing tools${normal}"
        echo "Current status: $current_status"
        OPTION=$(ugum choose "Install" "Uninstall" "Exit without changes")
        case "$OPTION" in
            "Install")
                install_asus_tools
                ;;
            "Uninstall")
                uninstall_asus_tools
                ;;
            *)
                echo "No changes made."
                ;;
        esac
        exit 0
    fi

# Install SteamCMD (https://developer.valvesoftware.com/wiki/SteamCMD). Options: status | install | uninstall
[group("gaming")]
get-steamcmd ACTION="":
    #!/usr/bin/bash
    get_status_token() {
        if [[ -f "$HOME/.steam/steamcmd.sh" ]] || [[ -f "$HOME/.local/bin/steamcmd" ]]; then
            echo "install"
        else
            echo "uninstall"
        fi
    }
    get_current_status() {
        if [[ "$(get_status_token)" == "install" ]]; then
            echo "Installed"
        else
            echo "Not Installed"
        fi
    }
    install_steamcmd() {
        if [[ $UID -eq 0 ]]; then
            echo >&2 "This ujust should not be run as root."
            exit 1
        fi
        echo 'Installing SteamCMD...'
        wget https://steamcdn-a.akamaihd.net/client/installer/steamcmd_linux.tar.gz -O /tmp/steamcmd.tar.gz
        mkdir -p ~/.steam
        tar -xvzf /tmp/steamcmd.tar.gz -C ~/.steam
        rm /tmp/steamcmd.tar.gz
        if [[ -f ~/.steam/steamcmd.sh ]]; then
            mkdir -p ~/.local/bin
            rm -f ~/.local/bin/steamcmd
            printf '#!/usr/bin/bash\nexec ~/.steam/steamcmd.sh "$@"\n' > ~/.local/bin/steamcmd
            chmod +x ~/.local/bin/steamcmd
        fi
    }
    uninstall_steamcmd() {
        rm -f "$HOME/.local/bin/steamcmd"
        rm -f "$HOME/.steam/steamcmd.sh"
        echo "SteamCMD has been uninstalled."
    }
    OPTION="{{ ACTION }}"
    if [[ "$OPTION" == "help" ]]; then
        echo "Usage: ujust get-steamcmd <option>"
        echo "  <option>: Specify the quick option to skip the prompt"
        echo "  Use 'status' to print the current portal token"
        echo "  Use 'install' to install SteamCMD"
        echo "  Use 'uninstall' to uninstall SteamCMD"
        exit 0
    elif [[ "$OPTION" == "status" ]]; then
        get_status_token
        exit $?
    elif [[ "$OPTION" == "install" ]]; then
        install_steamcmd
        exit 0
    elif [[ "$OPTION" == "uninstall" ]]; then
        uninstall_steamcmd
        exit 0
    elif [[ -z "$OPTION" ]]; then
        current_status=$(get_current_status)
        echo "${bold}SteamCMD${normal}"
        echo "Current status: $current_status"
        OPTION=$(ugum choose "Install" "Uninstall" "Exit without changes")
        case "$OPTION" in
            "Install")
                install_steamcmd
                ;;
            "Uninstall")
                uninstall_steamcmd
                ;;
            *)
                echo "No changes made."
                ;;
        esac
        exit 0
    fi

# Manage OpenRazer for Razer gaming hardware. Options: status | install | uninstall
[group("hardware")]
install-openrazer ACTION="":
    #!/usr/bin/bash
    set -eo pipefail
    source /usr/lib/ujust/ujust.sh
    layered_package() {
        local pkg="$1"
        rpm-ostree status --json | jq -e ".deployments[] | select(.booted == true) | .packages | index(\"$pkg\")" > /dev/null
    }
    flatpak_installed() {
        local app="$1"
        flatpak list --system --columns=application 2>/dev/null | grep -Fx "$app" >/dev/null
    }
    get_status_token() {
        if ! layered_package openrazer-daemon; then
            echo "uninstall"
        elif flatpak_installed xyz.z3ntu.razergenie; then
            echo "install-razer-genie"
        elif flatpak_installed app.polychromatic.controller; then
            echo "install-polychromatic"
        else
            echo "install"
        fi
    }
    get_current_status() {
        if ! [[ -f "$HOME/.config/systemd/user/openrazer-daemon.service" ]]; then
            echo "Not Installed"
        elif flatpak_installed xyz.z3ntu.razergenie; then
            echo "Installed (Razer Genie)"
        elif flatpak_installed app.polychromatic.controller; then
            echo "Installed (Polychromatic)"
        else
            echo "Installed"
        fi
    }
    install_openrazer() {
        local FRONTEND_OPTION="${1:-}"
        OPENRAZER_CONFIGURATOR_APP="None of openrazer frontend apps"
        if [[ -z "$FRONTEND_OPTION" ]]; then
            echo "${bold}Select OpenRazer Frontend Apps${normal}"
            FRONTEND_OPTION=$(ugum choose "Razer Genie" "Polychromatic" "None")
        fi
        if [[ "${FRONTEND_OPTION,,}" =~ ^razer[[:space:]]genie ]]; then
            echo "Installing Razer Genie..."
            flatpak remote-add --if-not-exists flathub https://flathub.org/repo/flathub.flatpakrepo
            flatpak --system install -y flathub xyz.z3ntu.razergenie
            OPENRAZER_CONFIGURATOR_APP="Razer Genie"
        elif [[ "${FRONTEND_OPTION,,}" =~ ^polychromatic ]]; then
            echo "Installing Polychromatic..."
            flatpak remote-add --if-not-exists flathub https://flathub.org/repo/flathub.flatpakrepo
            flatpak --system install -y flathub app.polychromatic.controller
            OPENRAZER_CONFIGURATOR_APP="Polychromatic"
        else
            echo "Not Selecting GUI Frontend"
        fi

        cleanup_layered_openrazer

        echo "Installing Openrazer..."
        mkdir -p /tmp/openrazer && \
        curl -s https://api.github.com/repos/openrazer/openrazer/releases/latest \
        | jq -r '.assets | sort_by(.created_at) | .[] | select (.name|test("openrazer.*tar.xz$")) | .browser_download_url' \
        | wget -qi - -O /tmp/openrazer/openrazer.tar.xz && \
        tar --strip-components=1 -xvf /tmp/openrazer/openrazer.tar.xz -C /tmp/openrazer >/dev/null 2>&1 && \
        cd /tmp/openrazer/daemon && \
        PREFIX=~/.local make install >/dev/null 2>&1 && \
        mkdir -p ~/.config/systemd/user/ && \
        mv ~/.local/lib/systemd/user/openrazer-daemon.service ~/.config/systemd/user && \
        pip install --user daemonize gobject && \
        mkdir -p ~/.config/openrazer && \
        cp ~/.local/share/openrazer/razer.conf.example ~/.config/openrazer/razer.conf && \
        systemctl --user daemon-reload && \
        systemctl enable --user --now openrazer-daemon
        if ! grep -q "plugdev" /etc/group; then
            sudo bash -c 'grep "plugdev" /lib/group >> /etc/group'
        fi
        sudo usermod -a -G plugdev "$USER"
        echo "$OPENRAZER_CONFIGURATOR_APP is installed"
        echo "Please re-login to apply needed changes."
    }
    cleanup_layered_openrazer() {
        if layered_package openrazer-daemon; then
            rpm-ostree uninstall -y openrazer-daemon
            echo "OpenRazer daemon RPM has been uninstalled. Please reboot to apply needed changes."
        else
            echo "OpenRazer daemon is not layered."
        fi
    }
    uninstall_openrazer() {
        systemctl disable --user --now openrazer-daemon
        cleanup_layered_openrazer
        rm ~/.local/bin/openrazer-daemon
        pip uninstall -y openrazer_daemon
        rm -rf ~/.local/share/openrazer
        rm ~/.local/share/man/man8/openrazer-daemon.8.gz
        rm ~/.local/share/man/man5/razer.conf.5.gz
        rm ~/.config/systemd/user/openrazer-daemon.service
        if flatpak_installed xyz.z3ntu.razergenie; then
            flatpak --system remove -y xyz.z3ntu.razergenie
        fi
        if flatpak_installed app.polychromatic.controller; then
            flatpak --system remove -y app.polychromatic.controller
        fi
    }
    OPTION="{{ ACTION }}"
    if [[ "$OPTION" == "help" ]]; then
        echo "Usage: ujust install-openrazer <option>"
        echo "  <option>: Specify the quick option to skip the prompt"
        echo "  Use 'status' to print the current portal token"
        echo "  Use 'install' to install OpenRazer without a frontend"
        echo "  Use 'install-razer-genie' to install OpenRazer with Razer Genie"
        echo "  Use 'install-polychromatic' to install OpenRazer with Polychromatic"
        echo "  Use 'uninstall' to uninstall OpenRazer"
        exit 0
    elif [[ "$OPTION" == "status" ]]; then
        get_status_token
        exit 0
    elif [[ "$OPTION" == "install" ]]; then
        install_openrazer "None"
        exit 0
    elif [[ "$OPTION" == "install-razer-genie" ]]; then
        install_openrazer "Razer Genie"
        exit 0
    elif [[ "$OPTION" == "install-polychromatic" ]]; then
        install_openrazer "Polychromatic"
        exit 0
    elif [[ "$OPTION" == "uninstall" ]]; then
        uninstall_openrazer
        exit 0
    elif [[ -z "$OPTION" ]]; then
        current_status=$(get_current_status)
        echo "${bold}OpenRazer${normal}"
        echo "Current status: $current_status"
        OPTION=$(ugum choose "Install" "Uninstall" "Exit without changes")
        case "$OPTION" in
            "Install")
                install_openrazer
                ;;
            "Uninstall")
                uninstall_openrazer
                ;;
            *)
                echo "No changes made."
                ;;
        esac
        exit 0
    fi

# Install EmuDeck (https://www.emudeck.com/). Options: status | install | uninstall
[group("gaming")]
get-emudeck ACTION="":
    #!/usr/bin/bash
    set -eo pipefail
    get_status_token() {
        if compgen -G "$HOME/Applications/*EmuDeck*.AppImage" > /dev/null; then
            echo "install"
        elif find "$HOME/.local/share/applications" -maxdepth 1 -type f -name "*.desktop" \
            \( -iname "*emudeck*" -o -iname "*org.emudeck.com*" \) 2>/dev/null | grep -q .; then
            echo "install"
        else
            echo "uninstall"
        fi
    }
    get_current_status() {
        if [[ "$(get_status_token)" == "install" ]]; then
            echo "Installed"
        else
            echo "Not Installed"
        fi
    }
    install_emudeck() {
        remote_appimage_url="$(
            curl -s https://api.github.com/repos/EmuDeck/emudeck-electron/releases/latest | \
            jq -r ".assets[] | select(.name | test(\".*x86_64.AppImage\")) | .browser_download_url"
        )"
        just _install_appimage_file "$remote_appimage_url"
    }
    uninstall_emudeck() {
        find "$HOME/Applications" -maxdepth 1 -type f -name "*EmuDeck*.AppImage" -delete 2>/dev/null || true
        find "$HOME/.local/share/applications" -maxdepth 1 -type f \
            \( -iname "*emudeck*.desktop" -o -iname "*org.emudeck.com*.desktop" \) \
            -delete 2>/dev/null || true
        find "$HOME/.local/share/icons" -type f \
            \( -iname "*emudeck*" -o -iname "*org.emudeck.com*" \) \
            -delete 2>/dev/null || true
        echo "EmuDeck has been uninstalled."
    }
    OPTION="{{ ACTION }}"
    if [[ "$OPTION" == "status" ]]; then
        get_status_token
        exit 0
    elif [[ "$OPTION" == "install" ]]; then
        install_emudeck
        exit 0
    elif [[ "$OPTION" == "uninstall" ]]; then
        uninstall_emudeck
        exit 0
    elif [[ -z "$OPTION" ]]; then
        current_status=$(get_current_status)
        echo "${bold}EmuDeck${normal}"
        echo "Current status: $current_status"
        OPTION=$(ugum choose "Install" "Uninstall" "Exit without changes")
        case "$OPTION" in
            "Install")
                install_emudeck
                ;;
            "Uninstall")
                uninstall_emudeck
                ;;
            *)
                echo "No changes made."
                ;;
        esac
        exit 0
    fi

# Manage OpenRGB (https://openrgb.org/). Options: status | install | uninstall
[group("hardware")]
openrgb ACTION="":
    #!/usr/bin/bash
    set -eo pipefail
    get_status_token() {
        if compgen -G "$HOME/Applications/*OpenRGB*.AppImage" > /dev/null; then
            echo "install"
        elif find "$HOME/.local/share/applications" -maxdepth 1 -type f -name "*.desktop" \
            \( -iname "*openrgb*" -o -iname "*org.openrgb*" \) 2>/dev/null | grep -q .; then
            echo "install"
        else
            echo "uninstall"
        fi
    }
    get_current_status() {
        if [[ "$(get_status_token)" == "install" ]]; then
            echo "Installed"
        else
            echo "Not Installed"
        fi
    }
    install_openrgb() {
        just _install_appimage_file "https://codeberg.org/OpenRGB/OpenRGB/releases/download/release_candidate_1.0rc2/OpenRGB_1.0rc2_x86_64_0fca93e.AppImage"
    }
    uninstall_openrgb() {
        find "$HOME/Applications" -maxdepth 1 -type f -name "*OpenRGB*.AppImage" -delete 2>/dev/null || true
        find "$HOME/.local/share/applications" -maxdepth 1 -type f \
            \( -iname "*openrgb*.desktop" -o -iname "*org.openrgb*.desktop" \) \
            -delete 2>/dev/null || true
        find "$HOME/.local/share/icons" -type f \
            \( -iname "*openrgb*" -o -iname "*org.openrgb*" \) \
            -delete 2>/dev/null || true
        echo "OpenRGB has been uninstalled."
    }
    OPTION="{{ ACTION }}"
    if [[ "$OPTION" == "status" ]]; then
        get_status_token
        exit 0
    elif [[ "$OPTION" == "install" ]]; then
        install_openrgb
        exit 0
    elif [[ "$OPTION" == "uninstall" ]]; then
        uninstall_openrgb
        exit 0
    elif [[ -z "$OPTION" ]]; then
        current_status=$(get_current_status)
        echo "${bold}OpenRGB${normal}"
        echo "Current status: $current_status"
        OPTION=$(ugum choose "Install" "Uninstall" "Exit without changes")
        case "$OPTION" in
            "Install")
                install_openrgb
                ;;
            "Uninstall")
                uninstall_openrgb
                ;;
            *)
                echo "No changes made."
                ;;
        esac
        exit 0
    fi

# Manage Boxtron, a Steam Play compatibility tool to run DOS games using native Linux DOSBox. Options: status | install | uninstall
[group("gaming")]
install-boxtron ACTION="":
    #!/usr/bin/bash
    source /usr/lib/ujust/ujust.sh
    boxtron_installed() {
        for base in "$HOME/.steam/root/compatibilitytools.d" "$HOME/.local/share/Steam/compatibilitytools.d"; do
            if [[ -d "$base/boxtron" ]] || [[ -d "$base/Boxtron" ]]; then
                return 0
            fi
        done
        return 1
    }
    get_status_token() {
        if boxtron_installed; then
            echo "install"
        else
            echo "uninstall"
        fi
    }
    get_current_status() {
        if [[ "$(get_status_token)" == "install" ]]; then
            echo "Installed"
        else
            echo "Not Installed"
        fi
    }
    install_boxtron() {
        just distrobox-check-fedora
        distrobox enter -n fedora -- bash -c '\
          sudo dnf install dosbox-staging inotify-tools timidity++ fluid-soundfont-gm -y && \
          cd ~/.steam/root/compatibilitytools.d/ && \
          curl -L https://github.com/dreamer/boxtron/releases/download/v0.5.4/boxtron.tar.xz | tar xJf - && \
          distrobox-export --bin /usr/bin/dosbox'
    }
    uninstall_boxtron() {
        removed=false
        for path in \
            "$HOME/.steam/root/compatibilitytools.d/boxtron" \
            "$HOME/.steam/root/compatibilitytools.d/Boxtron" \
            "$HOME/.local/share/Steam/compatibilitytools.d/boxtron" \
            "$HOME/.local/share/Steam/compatibilitytools.d/Boxtron"; do
            if [[ -e "$path" ]]; then
                rm -rf "$path"
                removed=true
            fi
        done
        if distrobox list 2>/dev/null | grep -qE '(^|[[:space:]])fedora([[:space:]]|$)'; then
            distrobox enter -n fedora -- bash -c 'distrobox-export --bin /usr/bin/dosbox --delete || true'
        fi
        if [[ "$removed" == "true" ]]; then
            echo "Boxtron has been uninstalled."
        else
            echo "Boxtron is not installed."
        fi
    }
    OPTION="{{ ACTION }}"
    if [[ "$OPTION" == "help" ]]; then
        echo "Usage: ujust install-boxtron <option>"
        echo "  <option>: Specify the quick option to skip the prompt"
        echo "  Use 'status' to print the current portal token"
        echo "  Use 'install' to install Boxtron"
        echo "  Use 'uninstall' to uninstall Boxtron"
        exit 0
    elif [[ "$OPTION" == "status" ]]; then
        get_status_token
        exit 0
    elif [[ "$OPTION" == "install" ]]; then
        install_boxtron
        exit 0
    elif [[ "$OPTION" == "uninstall" ]]; then
        uninstall_boxtron
        exit 0
    elif [[ -z "$OPTION" ]]; then
        current_status=$(get_current_status)
        echo "${bold}Boxtron${normal}"
        echo "Current status: $current_status"
        OPTION=$(ugum choose "Install" "Uninstall" "Exit without changes")
        case "$OPTION" in
            "Install")
                install_boxtron
                ;;
            "Uninstall")
                uninstall_boxtron
                ;;
            *)
                echo "No changes made."
                ;;
        esac
        exit 0
    fi

# Manage Resilio Sync, a file synchronization utility powered by BitTorrent. Options: status | install | uninstall
resilio-sync ACTION="":
    #!/usr/bin/bash
    set -eo pipefail
    has_fedora_distrobox() {
        distrobox list 2>/dev/null | grep -qE '(^|[[:space:]])fedora([[:space:]]|$)'
    }
    get_status_token() {
        if [[ -f "$HOME/.config/systemd/user/fedora-resilio-sync.service" ]] || systemctl --user is-enabled fedora-resilio-sync.service >/dev/null 2>&1; then
            echo "install"
        else
            echo "uninstall"
        fi
    }
    get_current_status() {
        if [[ "$(get_status_token)" == "install" ]]; then
            echo "Installed"
        else
            echo "Not Installed"
        fi
    }
    install_resilio_sync() {
        just distrobox-check-fedora
        distrobox-enter -n fedora -- bash -c 'sudo rpm --import https://linux-packages.resilio.com/resilio-sync/key.asc'
        distrobox-enter -n fedora --no-tty -- sudo tee /etc/yum.repos.d/resilio-sync.repo > /dev/null <<'EOF'
    [resilio-sync]
    name=Resilio Sync
    baseurl=https://linux-packages.resilio.com/resilio-sync/rpm/$basearch
    enabled=1
    gpgcheck=1
    EOF
        distrobox-enter -n fedora -- bash -c 'sudo dnf install -y resilio-sync'
        mkdir -p ~/.config/systemd/user/
        rm -f ~/.config/systemd/user/fedora-resilio-sync.service
        cat > ~/.config/systemd/user/fedora-resilio-sync.service <<'EOF'
    [Unit]
    Description=Resilio Sync per-user service
    After=network.target

    [Service]
    Type=simple
    ExecStart=/usr/bin/distrobox-enter -n fedora -- /usr/bin/rslsync --nodaemon

    [Install]
    WantedBy=default.target
    EOF
        systemctl --user daemon-reload
        systemctl enable --user --now fedora-resilio-sync.service
    }
    uninstall_resilio_sync() {
        systemctl --user disable --now fedora-resilio-sync.service 2>/dev/null || true
        rm -f ~/.config/systemd/user/fedora-resilio-sync.service
        systemctl --user daemon-reload
        if has_fedora_distrobox; then
            distrobox-enter -n fedora -- bash -c 'sudo dnf remove -y resilio-sync || true'
            distrobox-enter -n fedora -- bash -c 'sudo rm -f /etc/yum.repos.d/resilio-sync.repo'
        fi
        echo "Resilio Sync has been uninstalled."
    }
    OPTION="{{ ACTION }}"
    if [[ "$OPTION" == "status" ]]; then
        get_status_token
        exit 0
    elif [[ "$OPTION" == "install" ]]; then
        install_resilio_sync
        exit 0
    elif [[ "$OPTION" == "uninstall" ]]; then
        uninstall_resilio_sync
        exit 0
    elif [[ -z "$OPTION" ]]; then
        current_status=$(get_current_status)
        echo "${bold}Resilio Sync${normal}"
        echo "Current status: $current_status"
        OPTION=$(ugum choose "Install" "Uninstall" "Exit without changes")
        case "$OPTION" in
            "Install")
                install_resilio_sync
                ;;
            "Uninstall")
                uninstall_resilio_sync
                ;;
            *)
                echo "No changes made."
                ;;
        esac
        exit 0
    fi

# Manage OpenTabletDriver, an open source, cross-platform, user-mode tablet driver. Options: status | install | uninstall
[group("hardware")]
opentabletdriver ACTION="":
    #!/usr/bin/bash
    source /usr/lib/ujust/ujust.sh
    get_status_token() {
        if flatpak list --columns=application 2>/dev/null | grep -Fx 'net.opentabletdriver.OpenTabletDriver' >/dev/null || \
           [[ -f "$HOME/.config/systemd/user/opentabletdriver.service" ]]; then
            echo "install"
        else
            echo "uninstall"
        fi
    }
    get_current_status() {
        if [[ "$(get_status_token)" == "install" ]]; then
            echo "Installed"
        else
            echo "Not Installed"
        fi
    }
    install_opentabletdriver() {
        echo "Installing OpenTabletDriver..."
        mkdir -p /tmp/OpenTabletDriver && \
        curl -s https://api.github.com/repos/OpenTabletDriver/OpenTabletDriver/releases/latest \
        | jq -r '.assets | sort_by(.created_at) | .[] | select (.name|test("opentabletdriver.*linux-x64_binary.*tar.gz$")) | .browser_download_url' \
        | wget -qi - -O /tmp/OpenTabletDriver/opentabletdriver.tar.gz && \
        tar --strip-components=1 -xvzf /tmp/OpenTabletDriver/opentabletdriver.tar.gz -C /tmp/OpenTabletDriver && \
        sudo cp /tmp/OpenTabletDriver/etc/udev/rules.d/70-opentabletdriver.rules /etc/udev/rules.d/71-opentabletdriver.rules && \
        rm -rf /tmp/OpenTabletDriver && \
        flatpak remote-add --if-not-exists flathub https://flathub.org/repo/flathub.flatpakrepo && \
        flatpak --system install -y flathub net.opentabletdriver.OpenTabletDriver && \
        mkdir -p $HOME/.config/OpenTabletDriver && \
        flatpak override --user --filesystem=xdg-config/OpenTabletDriver net.opentabletdriver.OpenTabletDriver && \
        mkdir -p $HOME/.config/systemd/user && \
        curl -s https://raw.githubusercontent.com/flathub/net.opentabletdriver.OpenTabletDriver/48e27fe5fc2a26d3918880d292bb96dc66edf50b/scripts/opentabletdriver.service > $HOME/.config/systemd/user/opentabletdriver.service  && \
        systemctl --user daemon-reload && \
        systemctl enable --user --now opentabletdriver.service && \
        rpm-ostree kargs --append-if-missing=modprobe.blacklist=hid_uclogic --append-if-missing=modprobe.blacklist=wacom
    }
    uninstall_opentabletdriver() {
        echo "Uninstalling OpenTabletDriver..."
        sudo rm /etc/udev/rules.d/71-opentabletdriver.rules && \
        flatpak --system remove -y flathub net.opentabletdriver.OpenTabletDriver && \
        systemctl disable --user --now opentabletdriver.service && \
        rpm-ostree kargs --delete-if-present=modprobe.blacklist=hid_uclogic --delete-if-present=modprobe.blacklist=wacom
    }
    OPTION="{{ ACTION }}"
    if [[ "$OPTION" == "help" ]]; then
        echo "Usage: ujust opentabletdriver <option>"
        echo "  <option>: Specify the quick option to skip the prompt"
        echo "  Use 'status' to print the current portal token"
        echo "  Use 'install' to install OpenTabletDriver"
        echo "  Use 'uninstall' to uninstall OpenTabletDriver"
        exit 0
    elif [[ "$OPTION" == "status" ]]; then
        get_status_token
        exit $?
    elif [[ "$OPTION" == "install" ]]; then
        install_opentabletdriver
        exit 0
    elif [[ "$OPTION" == "uninstall" ]]; then
        uninstall_opentabletdriver
        exit 0
    elif [[ -z "$OPTION" ]]; then
        current_status=$(get_current_status)
        echo "${bold}OpenTabletDriver${normal}"
        echo "Current status: $current_status"
        OPTION=$(ugum choose "Install" "Uninstall" "Exit without changes")
        case "$OPTION" in
            "Install")
                install_opentabletdriver
                ;;
            "Uninstall")
                uninstall_opentabletdriver
                ;;
            *)
                echo "No changes made."
                ;;
        esac
        exit 0
    fi

# Create fedora distrobox if it doesn't exist
[private]
distrobox-check-fedora:
    #!/usr/bin/bash
    source /usr/lib/ujust/ujust.sh
    if grep -qvz "fedora" <<< $(distrobox list); then
      echo "Setting up Fedora distrobox"
      Assemble noconfirmcreate "" "fedora"
    fi

# Configure beesd for BTRFS filesystems
[group("system")]
configure-beesd ACTION="":
    #!/usr/bin/bash
    source /usr/lib/ujust/ujust.sh

    # Constants for bees hash table sizing
    readonly MIN_FS_TB=1
    readonly MAX_FS_TB=4
    readonly HASH_SIZE_MB_PER_TB=512

    remove_beesd_config() {
        local uuid="$1"
        echo "Removing configuration..."
        sudo systemctl disable --now "beesd@${uuid}.timer"
        sudo systemctl stop "beesd@${uuid}.service" 2>/dev/null || true
        sudo rm "/etc/bees/${uuid}.conf"
        sudo rm -f "/etc/systemd/system/beesd@${uuid}.service.d/override.conf"
        sudo rmdir "/etc/systemd/system/beesd@${uuid}.service.d" 2>/dev/null || true
        echo "Configuration removed and timer disabled."

        echo "Cleaning leftover data"
        fs_root=$(findmnt --source UUID="$uuid" -o TARGET,OPTIONS | grep "subvolid=5" | awk '{print $1}')
        is_manual_mount=false
        if [[ -z "$fs_root" ]]; then
            fs_root="/run/bees/mnt/${uuid}"
            sudo mkdir -p "$fs_root"
            if ! sudo mount -o subvolid=5 UUID="$uuid" "$fs_root"; then
                fs_root=""
            else
                is_manual_mount=true
            fi
        fi

        if [[ -n "$fs_root" ]]; then
            beeshome_id=$(sudo btrfs subvolume list "$fs_root" -t | grep "\.beeshome" | awk '{print $1}')
            if [[ -n "$beeshome_id" ]]; then
                echo "Found .beeshome subvolume with ID: $beeshome_id"
                sudo btrfs subvolume delete -i "$beeshome_id" "$fs_root"
                echo "Deleted .beeshome subvolume"
            else
                echo "No .beeshome subvolume found"
            fi

            if [[ "$is_manual_mount" == true ]]; then
                sudo umount "$fs_root"
                sleep 1
                # Device might still be busy
                # Not critical if this fails
                sudo rmdir "$fs_root" >/dev/null 2>&1
            fi
        fi

        sudo systemctl daemon-reload
    }

    while true; do
        # Get btrfs filesystem info
        mapfile -t raw_btrfs_output < <(sudo lsblk --fs --list --noheadings --output "NAME,UUID,SIZE" --filter 'FSTYPE == "btrfs"' --bytes)

        if [[ ${#raw_btrfs_output[@]} -eq 0 ]]; then
          echo "No BTRFS filesystems found."
          exit 0
        fi

        # Check for existing configurations
        unset configured_uuids
        declare -A configured_uuids
        if [[ -d "/etc/bees" ]]; then
            for config in /etc/bees/*.conf; do
                if [[ -f "$config" ]]; then
                    filename=$(basename "$config" .conf)
                    configured_uuids["$filename"]=1
                fi
            done
        fi

        # Create menu options and size map
        menu_options=()
        unset filesystem_size_map
        declare -A filesystem_size_map
        for line in "${raw_btrfs_output[@]}"; do
            read -r name uuid size_bytes <<< "$line"
            # Convert bytes to human readable for display
            size_human=$(numfmt --to=iec-i --suffix=B "$size_bytes")
            filesystem_size_map["$uuid"]="$size_bytes"

            if [[ -n "${configured_uuids[$uuid]}" ]]; then
                menu_options+=("$name $uuid $size_human (Configured)")
            else
                menu_options+=("$name $uuid $size_human")
            fi
        done
        menu_options+=("Exit")

        echo "Select a BTRFS filesystem:"
        CHOICE=$(ugum choose "${menu_options[@]}")

        if [[ "$CHOICE" == "Exit" ]] || [[ -z "$CHOICE" ]]; then
            exit 0
        fi

        UUID=$(echo "$CHOICE" | awk '{print $2}')
        SIZE_BYTES="${filesystem_size_map[$UUID]}"

        if [[ -f "/etc/bees/${UUID}.conf" ]]; then
            echo "Configuration already exists for UUID: ${UUID}"
            ACTION=$(ugum choose "Remove configuration" "Reinstall/Overwrite" "Back")
        else
            ACTION=$(ugum choose "Create configuration" "Back")
        fi

        case "$ACTION" in
            "Remove configuration")
                remove_beesd_config "$UUID"
                continue
                ;;
            "Back")
                continue
                ;;
            "")
                exit 0
                ;;
        esac

        # Round up to nearest TB by adding 0.5TB-->B and flooring
        size_tb=$(((SIZE_BYTES + 500000000000) / 1000**4))
        # Clamp filesystem size between min/max for hash table calculation
        # Avoid eating too much memory when bees starts
        size_tb=$(($size_tb < $MIN_FS_TB ? $MIN_FS_TB : $size_tb))
        size_tb=$(($size_tb > $MAX_FS_TB ? $MAX_FS_TB : $size_tb))
        # Bees Hash Table Sizing
        # Size MUST be multiple of 128KB
        # DB_SIZE=$((1024*1024*1024)) # 1G in bytes
        db_size=$((size_tb * $HASH_SIZE_MB_PER_TB * 1024**2))
        # Convert db_size from bytes to MB for memory threshold
        mem_thresh_mb=$((db_size / 1024**2))

        sudo mkdir -p /etc/bees
        sudo cp /usr/etc/bees/beesd.conf.sample "/etc/bees/${UUID}.conf"
        # https://github.com/Zygo/bees/blob/master/docs/options.md#load-management-options
        sudo sed -i "s/^UUID=.*/UUID=${UUID}/" "/etc/bees/${UUID}.conf"
        sudo sed -i "s/# DB_SIZE=.*/DB_SIZE=${db_size}/" "/etc/bees/${UUID}.conf"
        sudo sed -i "s/# OPTIONS=.*/OPTIONS=\"--strip-paths --no-timestamps --thread-factor 0.125 --thread-min 1 --throttle-factor 100 --verbose 5\"/" "/etc/bees/${UUID}.conf"
        echo "Created /etc/bees/${UUID}.conf with DB_SIZE=${db_size} bytes"

        # Only start the service if enough memory is free
        # Per service as hash table size may differ in each configuration
        sudo mkdir -p "/etc/systemd/system/beesd@${UUID}.service.d"
        {
            echo "[Service]"
            echo "ExecCondition=/bin/sh -c \"test \$(free -m | awk '/^Mem:/ {print \$7}') -gt ${mem_thresh_mb}\""
        } | sudo tee "/etc/systemd/system/beesd@${UUID}.service.d/override.conf" > /dev/null

        sudo systemctl daemon-reload
        sudo systemctl enable --now "beesd@${UUID}.timer"
    done

# Manage Cockpit, a web-based graphical interface for servers. Options: status | enable | disable
[group("apps")]
cockpit ACTION="":
    #!/usr/bin/bash
    source /usr/lib/ujust/ujust.sh
    OPTION="{{ ACTION }}"

    get_status_token() {
      if systemctl is-enabled --quiet cockpit.service; then
        echo "enable"
      else
        echo "disable"
      fi
    }

    get_current_status() {
      if [[ "$(get_status_token)" == "enable" ]]; then
        echo "${green}${bold}Enabled${normal}"
      else
        echo "${yellow}${bold}Disabled${normal}"
      fi
    }

    if [ "$OPTION" == "status" ]; then
      get_status_token
      exit 0
    fi

    if [ "$OPTION" == "" ]; then
      echo "${bold}Cockpit${normal}"
      echo "Current status: $(get_current_status)"
      OPTION=$(ugum choose "Enable" "Disable" "Exit without changes")
    fi

    case "$OPTION" in
      Enable|enable)
        sudo systemctl enable --now cockpit.service || exit $?
        # The Cockpit container logs in to this machine over SSH (127.0.0.1:22)
        if ! systemctl is-enabled --quiet sshd && ! systemctl is-enabled --quiet sshd.socket; then
          echo "${yellow}${bold}Note:${normal} Cockpit signs in to this machine over SSH, which is not enabled on boot."
          echo "Logging in to Cockpit will fail with \"Host is unknown\" whenever SSH is not running."
          echo "Enabling SSH also allows SSH logins to this machine from your network."
          SSH_OPTION="Skip"
          # Only prompt when chosen from the menu; explicit options stay non-interactive
          if [[ "$OPTION" == "Enable" ]]; then
            SSH_OPTION=$(ugum choose "Enable SSH" "Skip")
          fi
          if [[ "$SSH_OPTION" == "Enable SSH" ]]; then
            sudo systemctl enable --now sshd
          else
            echo "Run ${bold}ujust ssh enable${normal} to enable SSH later."
          fi
        fi
        ;;
      Disable|disable)
        sudo systemctl disable --now cockpit.service
        sudo systemctl stop cockpit-container.service
        sudo podman rm -f cockpit-ws
        ;;
      *)
        echo "No changes made."
        ;;
    esac

# Setup and configure Sunshine Game Streaming host. Options: status | enable-flatpak | enable-brew | update | disable | uninstall | portal | virtual-monitor
[group("gaming")]
setup-sunshine ACTION="":
    #!/usr/bin/bash
    source /usr/lib/ujust/ujust.sh
    OPTION={{ ACTION }}
    confirm() {
      local msg="$1"
      echo -n "$msg ${yellow}(Y/n)${normal} "
      read -r reply
      [[ -z "$reply" || "${reply,,}" =~ ^y ]]
    }
    press_any_key() {
      echo "Press Enter to continue..."
      read -r
    }
    sunshine_installed() {
      flatpak info dev.lizardbyte.app.Sunshine >/dev/null 2>&1
    }
    brew_sunshine_installed() {
      [[ -e /home/linuxbrew/.linuxbrew/opt/sunshine ||
        -d /home/linuxbrew/.linuxbrew/Cellar/sunshine ||
        -e /home/linuxbrew/.linuxbrew/opt/sunshine-beta ||
        -d /home/linuxbrew/.linuxbrew/Cellar/sunshine-beta ]]
    }
    get_status_token() {
      local flatpak_service_state beta_service_state service_state
      flatpak_service_state="$(systemctl is-enabled --user app-dev.lizardbyte.app.Sunshine 2>/dev/null || true)"
      if [[ "$flatpak_service_state" == "enabled" ]]; then
        echo "enable"
      elif brew_sunshine_installed; then
        echo "enable-brew"
      elif sunshine_installed; then
        echo "disable"
      else
        echo "uninstall"
      fi
    }
    override_service() {
      servicefile="[Unit]
    After=graphical-session.target xdg-desktop-autostart.target xdg-desktop-portal.service

    [Service]
    ExecStartPre=/bin/sleep 5
    ExecStopPost=/usr/libexec/sunshine-stop-vmon
    Restart=on-failure
    RestartSec=5s
    "
      if [[ $(systemctl --user cat homebrew.sunshine | grep sleep 2>/dev/null || true) == "" ]]; then
        systemctl --user edit --stdin homebrew.sunshine <<< "$servicefile"
      fi
    }
    virtual-monitor() {
      local FLATPAK_VMON_APP='{
        "auto-detach": true,
        "cmd": "",
        "elevated": false,
        "exclude-global-prep-cmd": false,
        "exit-timeout": 5,
        "image-path": "",
        "name": "Virtual Monitor",
        "output": "",
        "prep-cmd": [
            {
                "do": "sh -c \"flatpak-spawn --host --env=SUNSHINE_CLIENT_WIDTH=\\\"${SUNSHINE_CLIENT_WIDTH}\" --env=SUNSHINE_CLIENT_HEIGHT=\\\"${SUNSHINE_CLIENT_HEIGHT}\" --env=SUNSHINE_CLIENT_FPS=\\\"${SUNSHINE_CLIENT_FPS}\\\" --env=QT_QPA_PLATFORM=wayland --env=WAYLAND_DISPLAY=wayland-0 --env=XDG_RUNTIME_DIR=/run/user/1000 --env=DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/1000/bus /usr/libexec/sunshine-start-vmon\"",
                "undo": "sh -c \"flatpak-spawn --host env QT_QPA_PLATFORM=wayland WAYLAND_DISPLAY=wayland-0 XDG_RUNTIME_DIR=/run/user/1000 DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/1000/bus /usr/libexec/sunshine-stop-vmon\""
            }
        ],
        "wait-all": true
      }'
      local NORMAL_VMON_APP='{
        "auto-detach": true,
        "cmd": "",
        "elevated": false,
        "exclude-global-prep-cmd": false,
        "exit-timeout": 5,
        "image-path": "",
        "name": "Virtual Monitor",
        "output": "",
        "prep-cmd": [
            {
                "do": "sh -c \"/usr/libexec/sunshine-start-vmon\"",
                "undo": "sh -c \"/usr/libexec/sunshine-stop-vmon\""
            }
        ],
        "wait-all": true
      }'
      local FLATPAK_APP_CONF="$HOME/.var/app/dev.lizardbyte.app.Sunshine/config/sunshine/apps.json"
      local NORMAL_APP_CONF="$HOME/.config/sunshine/apps.json"
      if [[ -f "$FLATPAK_APP_CONF" ]]; then
        local APP_CONF="$FLATPAK_APP_CONF"
        local VMON_APP="$FLATPAK_VMON_APP"
      elif [[ -f "$NORMAL_APP_CONF" ]]; then
        local APP_CONF="$NORMAL_APP_CONF"
        local VMON_APP="$NORMAL_VMON_APP"
      else
        echo "No app config found! Is Sunshine installed?"
        exit 1
      fi
      local IMAGE_INFO="/usr/share/ublue-os/image-info.json"
      local BASE_IMAGE_NAME=$(jq -r '."base-image-name"' < $IMAGE_INFO)
      local IMAGE_NAME=$(jq -r '."image-name"' < $IMAGE_INFO)
      if [[ "$BASE_IMAGE_NAME" != "kinoite" ]]; then
        echo "Virtual monitors are only supported in KDE's KWin compositor! After applying the Error 503 Fix please reboot your system."
        echo "See ${bold}https://docs.bazzite.gg/Advanced/custom_resolution/${normal} for more information."
        press_any_key
        return 0
      fi
      if [[ "$IMAGE_NAME" =~ "deck" ]]; then
        echo "Virtual monitors are only supported in KDE's KWin compositor!"
        echo "See ${bold}https://docs.bazzite.gg/Advanced/custom_resolution/${normal} for more information."
        press_any_key
      fi
      local MON_OPTION=$(Choose "Add Virtual Monitor" "Fix Error 503" "Go Back" "Exit")
      case "$MON_OPTION" in
        "Add Virtual Monitor")
          TMP_FILE=$(mktemp)
          jq --argjson VMON_APP "$VMON_APP" '
            if .apps then
              if any(.apps[]; .name == $VMON_APP.name) then
                .apps |= map(if .name == $VMON_APP.name then $VMON_APP else . end)
              else
                .apps += [$VMON_APP]
              end
            else
              .apps = [$VMON_APP]
            end
          ' "$APP_CONF" > "$TMP_FILE"
          mv "$TMP_FILE" "$APP_CONF"
          echo "Successfully added/updated 'Virtual Monitor' in $APP_CONF"
          echo -e "[Service]\nExecStopPost=/usr/libexec/sunshine-stop-vmon" | systemctl --user edit app-dev.lizardbyte.app.Sunshine --stdin
          systemctl daemon-reload
          echo "Remember to set the Capture Method to ${bold}KWin Screencast${normal}."
          echo "${bold}Restart Sunshine${normal} for changes to takes effect."
          xdg-open "https://localhost:47990/troubleshooting"
          press_any_key
        ;;
        "Fix Error 503")
          echo "KWIN_WAYLAND_NO_PERMISSION_CHECKS=1" > $HOME/.config/environment.d/98-kwin-no-permission-checks.conf
          echo -n "Wrote in $HOME/.config/environment.d/98-kwin-no-permission-checks: "
          cat $HOME/.config/environment.d/98-kwin-no-permission-checks.conf
        ;;
        "Go Back")
          ujust setup-sunshine
        ;;
        *)
        ;;
      esac
    }

    if [ "$OPTION" == "help" ]; then
      echo "Usage: ujust setup-sunshine <option>"
      echo "  <option>: Specify the quick option to skip the prompt"
      echo "  Use 'status' to print the current portal status"
      echo "  Use 'enable' to enable the Sunshine service"
      echo "  Use 'disable' to disable the Sunshine service"
      echo "  Use 'uninstall' to uninstall the Sunshine Homebrew packages"
      echo "  Use 'portal' to open the Sunshine management portal"
      echo "  Use 'virtual-monitor' to configure virtual monitors"
      echo "  Use 'exit' to exit without making changes"
      exit 0
    elif [ "$OPTION" == "status" ]; then
      get_status_token
      exit $?
    elif [ "$OPTION" == "" ]; then
      case "$(get_status_token)" in
        "enable-brew")
          SERVICE_STATE="${yellow}${b}Enabled (Brew)${n}"
          ;;
        "enable")
          SERVICE_STATE="${green}${b}Enabled${n}"
          ;;
        "uninstall")
          SERVICE_STATE="${red}${b}Not Installed${n}"
          ;;
        *)
          SERVICE_STATE="${yellow}${b}Disabled${n}"
          ;;
      esac
      echo "Service is $SERVICE_STATE"
      OPTION=$(Choose "Enable (Flatpak)" "Enable (Brew)" "Update" "Disable Service" "Uninstall" "Open Portal" "Configure Virtual Monitor" "Exit")
    fi
    if [[ "${OPTION,,}" =~ ^enable.*brew ]]; then
      if [[ $(cat /etc/bazzite/image_name) =~ deck ]]; then
        echo "You are about to install the Sunshine package via brew."
        echo "Read ${b}http://docs.bazzite.gg/Advanced/sunshine/#setting-up-sunshine-on-deck-images${n} to learn more."
      else
        echo "This option is primarily intended for users of the Deck image as the flatpak does not support capture via Kernel Mode Setting (KMS)."
        echo "Installing ${yellow}Sunshine${n} stable with the ${b}'Enable (Flatpak)'${n} option is going to be better for just about everyone else."
        echo "Alternatively, you may also install sunshine by: "
        echo "  1) obtaining and installing the beta flatpak manually from their GitHub repository;"
        echo "  2) layering from either the official or community-maintained COPR."
        echo "Only proceed if you know what you are doing. Read ${b}http://docs.bazzite.gg/Advanced/sunshine/#installing-sunshine-beta${n} to learn more."
      fi
      echo ""
      if confirm "Confirm to proceed with installing the Sunshine via brew? (This will remove any existing Sunshine installation!)"; then
        echo "Disabling any previous ${yellow}Sunshine${n} services..."
        systemctl --user disable --now app-dev.lizardbyte.app.Sunshine.service || true
        if [ -x /home/linuxbrew/.linuxbrew/bin/brew ]; then
          echo "Setting up Homebrew environment..."
          eval "$(/home/linuxbrew/.linuxbrew/bin/brew shellenv)"
        fi
        brew trust LizardByte/homebrew
        brew tap LizardByte/homebrew
        echo "${b}Cleaning${n} up any existing beta ${yellow}Sunshine-beta${n} install before installing stable..."
        flatpak run --command=remove-additional-install.sh dev.lizardbyte.app.Sunshine || true
        flatpak uninstall -y dev.lizardbyte.app.Sunshine || true
        brew services stop sunshine-beta || true
        brew unpin sunshine-beta || true
        brew uninstall sunshine-beta || true
        brew services stop sunshine || true
        brew unpin sunshine || true
        brew uninstall sunshine || true
        brew install sunshine
        brew pin sunshine
        if ! sunshine_bin="$(command -v sunshine)"; then
          echo "${yellow}Sunshine${n} was not found on PATH after installation." >&2
          exit 1
        fi
        sudo /usr/libexec/sunshine-postinst
        if [[ $(cat /etc/bazzite/image_name) =~ deck ]]; then
          echo "${b}Deck Image detected.${n} Automatically configuring options for streaming on Game Mode..."
          SUNSHINE_CONF="$HOME/.config/sunshine/sunshine.conf"
          mkdir -p "$(dirname "$SUNSHINE_CONF")"
          if grep -q "^capture" "$SUNSHINE_CONF" 2>/dev/null; then
            sed -i 's/^capture=.*/capture = kms/' "$SUNSHINE_CONF"
          else
            echo "capture = kms" >> "$SUNSHINE_CONF"
          fi
          if grep -q "^system_tray" "$SUNSHINE_CONF" 2>/dev/null; then
            sed -i 's/^system_tray=.*/system_tray = disabled/' "$SUNSHINE_CONF"
          else
            echo "system_tray = disabled" >> "$SUNSHINE_CONF"
          fi
        fi
        brew services start sunshine
        override_service
      fi
    elif [[ "${OPTION,,}" =~ ^enable ]]; then
      if [[ $(cat /etc/bazzite/image_name) =~ deck ]]; then
        echo "Deck Images make use of Valve's gamescope microcompositor while in Game Mode."
        echo "To stream on Game Mode, capture using ${b}Kernel Mode Setting${n} must be used, which is not supported by the Flatpak package."
        echo "Read ${b}http://docs.bazzite.gg/Advanced/sunshine/#setting-up-sunshine-on-deck-images${n} to learn more."
        if ! confirm "You may still stream on Desktop Mode by installing the flatpak. Continue?"; then
          echo "Exiting..."
          exit 0
        fi
      fi
      echo "Disabling any previous Flatpak ${yellow}Sunshine${n} service..."
      systemctl --user disable --now app-dev.lizardbyte.app.Sunshine.service || true
      if [[ "$(get_status_token)" == "enable-brew" ]]; then
        if [ -x /home/linuxbrew/.linuxbrew/bin/brew ]; then
          echo "Setting up Homebrew environment..."
          eval "$(/home/linuxbrew/.linuxbrew/bin/brew shellenv)"
        fi
        brew tap LizardByte/homebrew
        echo "Cleaning up any existing brew ${yellow}Sunshine${n} installs"
        brew services stop sunshine-beta || true
        brew unpin sunshine-beta || true
        brew uninstall sunshine-beta || true
        brew services stop sunshine || true
        brew unpin sunshine || true
        brew uninstall sunshine || true
      fi
      flatpak install --system -y dev.lizardbyte.app.Sunshine
      flatpak run --command=additional-install.sh dev.lizardbyte.app.Sunshine
      systemctl --user enable --now app-dev.lizardbyte.app.Sunshine

    elif [[ "${OPTION,,}" =~ ^(update|upgrade) ]]; then
      if [[ "$(get_status_token)" == "uninstall" ]]; then
        echo "An upgrade was attempted but ${yellow}Sunshine${n} was not installed." >&2
        exit 1
      fi
      if [[ "$(journalctl --no-hostname -b 0 -g 'Setting default sink to:')" != "-- No entries --" ]]; then
        if ! confirm "Updating ${yellow}Sunshine${n} while streaming may leave you with a broken stream if you don't have physical access to the machine! Continue anyways?"; then
          echo "Exiting..."
          exit 0
        fi
      fi
      if [[ "$(get_status_token)" == "enable-brew" ]]; then
        if [ -x /home/linuxbrew/.linuxbrew/bin/brew ]; then
          echo "Setting up Homebrew environment..."
          eval "$(/home/linuxbrew/.linuxbrew/bin/brew shellenv)"
        fi
        brew services stop sunshine || true
        brew unpin sunshine || true
        brew upgrade sunshine || true
        brew pin sunshine
        sudo /usr/libexec/sunshine-postinst
        brew services start sunshine
        override_service
      elif [[ "$(get_status_token)" == "enable" ]]; then
        flatpak update dev.lizardbyte.app.Sunshine
      fi
    elif [[ "${OPTION,,}" =~ ^disable ]]; then
      if [[ "$(get_status_token)" == "enable-brew" ]]; then
        if [ -x /home/linuxbrew/.linuxbrew/bin/brew ]; then
          echo "Setting up Homebrew environment..."
          eval "$(/home/linuxbrew/.linuxbrew/bin/brew shellenv)"
        fi
        brew services stop sunshine || true
        brew services stop sunshine-beta || true
      fi
      systemctl --user disable --now app-dev.lizardbyte.app.Sunshine.service || true
    elif [[ "${OPTION,,}" =~ ^uninstall ]]; then
      if [[ "$(get_status_token)" == "enable-brew" ]]; then
        if [ -x /home/linuxbrew/.linuxbrew/bin/brew ]; then
          echo "Setting up Homebrew environment..."
          eval "$(/home/linuxbrew/.linuxbrew/bin/brew shellenv)"
        fi
        brew services stop sunshine || true
        brew services stop sunshine-beta || true
        brew unpin sunshine || true
        brew unpin sunshine-beta || true
        brew uninstall sunshine || true
        brew uninstall sunshine-beta || true
      else
        systemctl --user disable --now app-dev.lizardbyte.app.Sunshine.service || true
        flatpak run --command=remove-additional-install.sh dev.lizardbyte.app.Sunshine || true
        if confirm "Also delete ${yellow}Sunshine${n} configurations?"; then
          flatpak uninstall --delete-data -y dev.lizardbyte.app.Sunshine || true
        else
          flatpak uninstall -y dev.lizardbyte.app.Sunshine || true
        fi
      fi
      echo "${yellow}Sunshine${n} is now uninstalled."
    elif [[ "${OPTION,,}" =~ ^(virtual-monitor|"configure virtual monitor") ]]; then
      virtual-monitor
    elif [[ "${OPTION,,}" =~ ^(portal|open) ]]; then
      echo "Opening ${yellow}Sunshine${n} management portal..."
      xdg-open https://localhost:47990
    elif [[ "${OPTION,,}" =~ ^exit ]]; then
      echo "Exiting without making changes."
      exit 0
    fi

# Launch Waydroid configuration helper. Options: init | configure | gpu | integration | reset | helper
[group("apps")]
configure-waydroid ACTION="":
    #!/usr/bin/bash
    source /usr/lib/ujust/ujust.sh
    IMAGE_INFO="/usr/share/ublue-os/image-info.json"
    IMAGE_NAME=$(jq -r '."image-name"' < $IMAGE_INFO)
    OPTION={{ ACTION }}
    # Bazzite's NVIDIA images replace stock Waydroid (waydroid-nvidia). Two of the
    # options below do not apply there: the graphics stack is installed by
    # waydroid-nvidia-setup, and rebinding a render node breaks that stack.
    WAYDROID_NVIDIA=0
    command -v waydroid-nvidia-setup >/dev/null 2>&1 && WAYDROID_NVIDIA=1
    if [ "$OPTION" == "help" ]; then
      echo "Usage: ujust configure-waydroid <option>"
      echo "  <option>: Specify the quick option to skip the prompt"
      echo "  Use 'init' to select Initialize Waydroid"
      echo "  Use 'configure' to select Configure Waydroid"
      if [[ $WAYDROID_NVIDIA == 0 ]]; then
        echo "  Use 'gpu' to choose Select GPU for Waydroid"
      fi
      echo "  Use 'integration' to enable desktop window integration for Waydroid"
      echo "  Use 'reset' to reset Waydroid"
      echo "  Use 'helper' to install waydroid-helper (https://github.com/waydroid-helper/waydroid-helper)"
      exit 0
    elif [ "$OPTION" == "" ]; then
      echo "${bold}Waydroid Setup${normal}"
      echo "Please read the $(Urllink "https://docs.bazzite.gg/Installing_and_Managing_Software/Waydroid_Setup_Guide/" "Waydroid setup documentation") before continuing"
      if [[ $WAYDROID_NVIDIA == 1 ]]; then
        OPTION=$(Choose "Initialize Waydroid" "Configure Waydroid" "Reset Waydroid (also removes waydroid-related files from user folder)" "Install waydroid-helper (https://github.com/waydroid-helper/waydroid-helper)")
      else
        OPTION=$(Choose "Initialize Waydroid" "Configure Waydroid" "Select GPU for Waydroid" "Reset Waydroid (also removes waydroid-related files from user folder)" "Install waydroid-helper (https://github.com/waydroid-helper/waydroid-helper)")
      fi
    fi
    if [[ "${OPTION,,}" =~ ^init ]]; then
      if [[ ! $IMAGE_NAME =~ "deck" && ! $IMAGE_NAME =~ "ally" ]]; then
        # Enable but do not start: `waydroid init` below downloads the images the
        # container needs, and on NVIDIA images waydroid-nvidia-setup has to run
        # before the first start.
        sudo systemctl enable waydroid-container
      fi
      echo "This might take a bit, please be patient"
      sudo waydroid init -c 'https://ota.waydro.id/system' -v 'https://ota.waydro.id/vendor'
      sudo restorecon -R /var/lib/waydroid
      if [[ $WAYDROID_NVIDIA == 1 ]]; then
        # The NVIDIA images replace the guest graphics stack. Without this step
        # Waydroid stays on the iGPU/software renderer (slow apps) or, on
        # NVIDIA-only systems, SurfaceFlinger crash-loops. The setup needs the
        # container stopped: its vendor.img is loop-mounted while it runs.
        echo "NVIDIA image detected, installing the NVIDIA graphics stack for Waydroid"
        sudo systemctl stop waydroid-container 2>/dev/null || true
        sudo waydroid-nvidia-setup
      fi
      if [[ ! $IMAGE_NAME =~ "deck" && ! $IMAGE_NAME =~ "ally" ]]; then
        sudo systemctl start waydroid-container
      fi
      mkdir -p ~/.local/share/applications
      cp /usr/share/applications/waydroid-container-restart.desktop ~/.local/share/applications
      echo "Waydroid has been initialized, please run waydroid once before you Configure Waydroid"
    elif [[ "${OPTION,,}" =~ ^configure ]]; then
      git clone https://github.com/ublue-os/waydroid_script.git --depth 1 /tmp/waydroid_script
      python -m venv /tmp/waydroid_script/venv
      source /tmp/waydroid_script/venv/bin/activate
      sudo pip install -r /tmp/waydroid_script/requirements.txt
      sudo /tmp/waydroid_script/main.py
      deactivate
      sudo rm -rf /tmp/waydroid_script
    elif [[ "${OPTION,,}" =~ gpu ]]; then
      if [[ $WAYDROID_NVIDIA == 1 ]]; then
        echo "${bold}This image ships waydroid-nvidia${normal}"
        echo "Selecting a GPU here only rebinds a render node inside the container; it does"
        echo "not configure the NVIDIA graphics stack and leaves Waydroid on a black screen."
        echo "Use 'ujust configure-waydroid init' on a fresh install, or"
        echo "'sudo waydroid-nvidia-setup' on an existing one."
        exit 1
      fi
      sudo /usr/bin/waydroid-choose-gpu
    elif [[ "${OPTION,,}" =~ integration ]]; then
      waydroid prop set persist.waydroid.multi_windows true
    elif [[ "${OPTION,,}" =~ ^reset ]]; then
      echo "Resetting Waydroid"
      bash -c 'sudo rm -rf /var/lib/waydroid /home/.waydroid ~/waydroid ~/.share/waydroid ~/.local/share/applications/*aydroid* ~/.local/share/waydroid'
      echo "Waydroid has been reset"
    elif [[ "${OPTION,,}" =~ helper ]]; then
      echo "Installing waydroid-helper"
      if grep -q 'it.mijorus.gearlever' <<< $(flatpak list); then
          wget \
              $(curl -s https://api.github.com/repos/waydroid-helper/waydroid-helper/releases/latest | \
              jq -r ".assets[] | select(.name | test(\".*x86_64.AppImage\")) | .browser_download_url") \
              -O $HOME/Downloads/waydroid-helper.AppImage
          chmod +x $HOME/Downloads/waydroid-helper.AppImage
          echo "Download complete, add it to your app menu via Gear Lever"
          flatpak run it.mijorus.gearlever $HOME/Downloads/waydroid-helper.AppImage
      else
          wget \
              $(curl -s https://api.github.com/repos/waydroid-helper/waydroid-helper/releases/latest | \
              jq -r ".assets[] | select(.name | test(\".*AppImage\")) | .browser_download_url") \
              -O $HOME/Desktop/waydroid-helper.AppImage
          chmod +x $HOME/Desktop/waydroid-helper.AppImage
          echo "Install complete, it has been added to your Desktop"
      fi
    fi

# Add virtual audio channels/sinks named Game, Voice, Browser and Music which you can split audio to using qpwgraph, Helvum, Carla or other PipeWire patchbays for use in OBS and other use cases
[group("audio")]
setup-virtual-channels ACTION="":
    #!/usr/bin/bash
    source /usr/lib/ujust/ujust.sh
    CONFIG_FILE="$HOME/.config/pipewire/pipewire.conf.d/virtual-channels.conf"
    get_status_token() {
      if [[ -f "$CONFIG_FILE" ]]; then
        echo "create"
      else
        echo "remove"
      fi
    }
    get_current_status() {
      if [[ "$(get_status_token)" == "create" ]]; then
        echo "Enabled"
      else
        echo "Disabled"
      fi
    }
    OPTION="{{ ACTION }}"
    if [ "$OPTION" == "help" ]; then
      echo "Usage: ujust setup-virtual-channels <option>"
      echo "  <option>: Specify the quick option to skip the prompt"
      echo "  Use 'status' to print the current portal token"
      echo "  Use 'create' to select Create Virtual Audio Channels"
      echo "  Use 'remove' to select Remove Virtual Audio Channels"
      exit 0
    elif [ "$OPTION" == "status" ]; then
      get_status_token
      exit 0
    elif [ "$OPTION" == "" ]; then
      echo "${bold}Virtual Audio Channels configuration${normal}"
      echo "Current status: $(get_current_status)"
      OPTION=$(ugum choose "Create Virtual Audio Channels" "Remove Virtual Audio Channels" "Exit without changes")
    fi
    if [[ "${OPTION,,}" =~ ^create ]]; then
      IMAGE_INFO="/usr/share/ublue-os/image-info.json"
      IMAGE_NAME=$(jq -r '."image-name"' < $IMAGE_INFO)
      # Set default props, for deck images make sure default output is valves virtual-sink
      PROPS='node.name      = "playback.game_output"
                    audio.position = [ FL FR ]
                    node.passive   = true'
      if [[ "$IMAGE_NAME" =~ deck ]]; then
        PROPS='node.name      = "playback.game_output"
                    audio.position = [ FL FR ]
                    node.passive   = true
                    target.object = "input.virtual-sink"'
      fi
      mkdir -p ~/.config/pipewire/pipewire.conf.d
      PLAYBACK_PROPS=$PROPS bash -c 'cat << EOL > ~/.config/pipewire/pipewire.conf.d/virtual-channels.conf
    context.modules = [
        { name = libpipewire-module-loopback
            args = {
                node.description = "Game"
                capture.props = {
                    node.name      = "game_output"
                    media.class    = "Audio/Sink"
                    audio.position = [ FL FR ]
                }
                playback.props = {
                    $PLAYBACK_PROPS
                }
            }
        }
        { name = libpipewire-module-loopback
            args = {
                node.description = "Voice"
                capture.props = {
                    node.name      = "voice_output"
                    media.class    = "Audio/Sink"
                    audio.position = [ FL FR ]
                }
                playback.props = {
                    $PLAYBACK_PROPS
                }
            }
        }
        { name = libpipewire-module-loopback
            args = {
                node.description = "Browser"
                capture.props = {
                    node.name      = "browser_output"
                    media.class    = "Audio/Sink"
                    audio.position = [ FL FR ]
                }
                playback.props = {
                    $PLAYBACK_PROPS
                }
            }
        }
        { name = libpipewire-module-loopback
            args = {
                node.description = "Music"
                capture.props = {
                    node.name      = "music_output"
                    media.class    = "Audio/Sink"
                    audio.position = [ FL FR ]
                }
                playback.props = {
                    $PLAYBACK_PROPS
                }
            }
        }
    ]
    EOL'
      echo "Next time you log in, you will have audio channels for Game, Voice, Browser, Music that you can route game audio to"
      echo "using programs like Pulseaudio volume control, coppwr, qpwgraph, helvum or carla."
      echo "You can also add these channels to OBS audio mixer for separate audio control for yourself and your viewers."
      echo "NOTE: It is recommended to mute the virtual channels so you do not have to listen to them twice if you are not exclusively routing the audio through said channel instead of splitting audio to them."
    elif [[ "${OPTION,,}" =~ ^remove ]]; then
      rm -f "$CONFIG_FILE"
      echo "Virtual audio channels config removed, the channels will be removed next time you login."
    fi

# Setup a virtual 7.1 surround sink for headphones using the PipeWire spatializer module
[group("audio")]
setup-virtual-surround ACTION="":
    #!/usr/bin/bash
    source /usr/lib/ujust/ujust.sh
    CONFIG_FILE="$HOME/.config/pipewire/pipewire.conf.d/spatializer-7.1.conf"
    LEGACY_CONFIG_FILE="$HOME/.config/pipewire/pipewire.conf.d/virtual-surround-71.conf"
    HRTF_FILE="$HOME/.config/pipewire/hrtf-sofa/sadie_d1.sofa"
    get_status_token() {
      if [[ -f "$CONFIG_FILE" && -f "$HRTF_FILE" ]]; then
        echo "enable"
      else
        echo "disable"
      fi
    }
    get_current_status() {
      if [[ "$(get_status_token)" == "enable" ]]; then
        echo "Enabled"
      elif [[ -f "$CONFIG_FILE" || -f "$HRTF_FILE" ]]; then
        echo "Partially Enabled"
      else
        echo "Disabled"
      fi
    }
    OPTION="{{ ACTION }}"
    if [ "$OPTION" == "help" ]; then
      echo "Usage: ujust setup-virtual-surround <option>"
      echo "  <option>: Specify the quick option to skip the prompt"
      echo "  Use 'status' to print the current portal token"
      echo "  Use 'enable' to select Enable Virtual Headphone Surround"
      echo "  Use 'disable' to select Disable Virtual Headphone Surround"
      exit 0
    elif [ "$OPTION" == "status" ]; then
      get_status_token
      exit 0
    elif [ "$OPTION" == "" ]; then
      echo "${bold}Virtual Headphone Surround configuration${normal}"
      echo "Current status: $(get_current_status)"
      OPTION=$(ugum choose "Enable Virtual Headphone Surround" "Disable Virtual Headphone Surround" "Exit without changes")
    fi
    if [[ "${OPTION,,}" =~ ^enable ]]; then
      mkdir -p ~/.config/pipewire/pipewire.conf.d
      mkdir -p ~/.config/pipewire/hrtf-sofa
      echo "Downloading Valve's Steam Audio HRTF..."
      wget -O "$HRTF_FILE" https://github.com/ValveSoftware/steam-audio/raw/480dd64f513cc8a6437e7d5b9eb0d3f1d30c2fac/core/data/hrtf/sadie_d1.sofa
      if [ -f "$LEGACY_CONFIG_FILE" ]; then
        mv "$LEGACY_CONFIG_FILE" ~/.config/pipewire/virtual-surround-71.conf.bak
      fi
      bash -c 'cat << SPATIALIZER > ~/.config/pipewire/pipewire.conf.d/spatializer-7.1.conf
    # Headphone surround sink
    #
    # Adjust the paths to the sofa file to match your system.
    # Preferably, use absolute paths.
    #
    context.modules = [
        { name = libpipewire-module-filter-chain
            flags = [ nofail ]
            args = {
                node.description = "Virtual Headphone Surround"
                media.name       = "Virtual Headphone Surround"
                filter.graph = {
                    nodes = [
                        {
                            type = sofa
                            label = spatializer
                            name = spFL
                            config = {
                                filename = "$HOME/.config/pipewire/hrtf-sofa/sadie_d1.sofa"
                            }
                            control = {
                                "Azimuth"    = 30.0
                                "Elevation"  = 0.0
                                "Radius"     = 3.0
                            }
                        }
                        {
                            type = sofa
                            label = spatializer
                            name = spFR
                            config = {
                                filename = "$HOME/.config/pipewire/hrtf-sofa/sadie_d1.sofa"
                            }
                            control = {
                                "Azimuth"    = 330.0
                                "Elevation"  = 0.0
                                "Radius"     = 3.0
                            }
                        }
                        {
                            type = sofa
                            label = spatializer
                            name = spFC
                            config = {
                                filename = "$HOME/.config/pipewire/hrtf-sofa/sadie_d1.sofa"
                            }
                            control = {
                                "Azimuth"    = 0.0
                                "Elevation"  = 0.0
                                "Radius"     = 3.0
                            }
                        }
                        {
                            type = sofa
                            label = spatializer
                            name = spRL
                            config = {
                                filename = "$HOME/.config/pipewire/hrtf-sofa/sadie_d1.sofa"
                            }
                            control = {
                                "Azimuth"    = 150.0
                                "Elevation"  = 0.0
                                "Radius"     = 3.0
                            }
                        }
                        {
                            type = sofa
                            label = spatializer
                            name = spRR
                            config = {
                                filename = "$HOME/.config/pipewire/hrtf-sofa/sadie_d1.sofa"
                            }
                            control = {
                                "Azimuth"    = 210.0
                                "Elevation"  = 0.0
                                "Radius"     = 3.0
                            }
                        }
                        {
                            type = sofa
                            label = spatializer
                            name = spSL
                            config = {
                                filename = "$HOME/.config/pipewire/hrtf-sofa/sadie_d1.sofa"
                            }
                            control = {
                                "Azimuth"    = 90.0
                                "Elevation"  = 0.0
                                "Radius"     = 3.0
                            }
                        }
                        {
                            type = sofa
                            label = spatializer
                            name = spSR
                            config = {
                                filename = "$HOME/.config/pipewire/hrtf-sofa/sadie_d1.sofa"
                            }
                            control = {
                                "Azimuth"    = 270.0
                                "Elevation"  = 0.0
                                "Radius"     = 3.0
                            }
                        }
                        {
                            type = sofa
                            label = spatializer
                            name = spLFE
                            config = {
                                filename = "$HOME/.config/pipewire/hrtf-sofa/sadie_d1.sofa"
                            }
                            control = {
                                "Azimuth"    = 0.0
                                "Elevation"  = -60.0
                                "Radius"     = 3.0
                            }
                        }

                        { type = builtin label = mixer name = mixL }
                        { type = builtin label = mixer name = mixR }
                    ]
                    links = [
                        # output
                        { output = "spFL:Out L"  input="mixL:In 1" }
                        { output = "spFL:Out R"  input="mixR:In 1" }
                        { output = "spFR:Out L"  input="mixL:In 2" }
                        { output = "spFR:Out R"  input="mixR:In 2" }
                        { output = "spFC:Out L"  input="mixL:In 3" }
                        { output = "spFC:Out R"  input="mixR:In 3" }
                        { output = "spRL:Out L"  input="mixL:In 4" }
                        { output = "spRL:Out R"  input="mixR:In 4" }
                        { output = "spRR:Out L"  input="mixL:In 5" }
                        { output = "spRR:Out R"  input="mixR:In 5" }
                        { output = "spSL:Out L"  input="mixL:In 6" }
                        { output = "spSL:Out R"  input="mixR:In 6" }
                        { output = "spSR:Out L"  input="mixL:In 7" }
                        { output = "spSR:Out R"  input="mixR:In 7" }
                        { output = "spLFE:Out L" input="mixL:In 8" }
                        { output = "spLFE:Out R" input="mixR:In 8" }
                    ]
                    inputs  = [ "spFL:In" "spFR:In" "spFC:In" "spLFE:In" "spRL:In" "spRR:In", "spSL:In", "spSR:In" ]
                    outputs = [ "mixL:Out" "mixR:Out" ]
                }
                capture.props = {
                    node.name      = "effect_input.spatializer"
                    media.class    = Audio/Sink
                    audio.channels = 8
                    audio.position = [ FL FR FC LFE RL RR SL SR ]
                }
                playback.props = {
                    node.name      = "effect_output.spatializer"
                    node.passive   = true
                    audio.channels = 2
                    audio.position = [ FL FR ]
                    channelmix.max-volume = 0.255
                }
            }
        }
    ]
    SPATIALIZER'
      echo ""
      echo "Virtual surround sound has been successfully set up. Reboot your system or restart PipeWire for changes to take effect. ${bold}TIP:${normal} Use Bazzite Portal > Troubleshooting > Restart PipeWire or run 'ujust restart-pipewire' in the Terminal. Select 'Virtual Headphone Surround' as the default audio device to enable surround virtualization. ${bold}This setup is incompatible with EasyEffects or JamesDSP;${normal} make sure neither is currently running."
    elif [[ "${OPTION,,}" =~ ^disable ]]; then
      if [ -f "$LEGACY_CONFIG_FILE" ]; then
        rm "$LEGACY_CONFIG_FILE"
      fi
      rm -f "$CONFIG_FILE"
      rm -f "$HRTF_FILE"
      echo "Virtual surround configuration file and HRTF removed, please reboot or restart PipeWire for changes to take effect. ${bold}TIP:${normal} Use Bazzite Portal > Troubleshooting > Restart PipeWire or run 'ujust restart-pipewire'."
    fi

# Encode all audio as Dolby Digital 5.1 (AC3) and send it over HDMI, for TVs and AV receivers that only accept stereo PCM over HDMI ARC/eARC
[group("audio")]
setup-ac3-surround ACTION="":
    #!/usr/bin/bash
    source /usr/lib/ujust/ujust.sh
    set -euo pipefail

    # Based on Basso's AC3-over-HDMI guide, which is also the place to look when troubleshooting:
    # https://gist.github.com/basso/04cbdc9cad5629f2ae83a941875c4ad5

    ASOUNDRC="${HOME}/.asoundrc"
    STATE_DIR="${HOME}/.config/ac3-surround"
    UNIT_DIR="${HOME}/.config/systemd/user"
    # Overridable so a candidate template can be tested before it ships in an image.
    TEMPLATE="${AC3_SURROUND_TEMPLATE:-/usr/share/ublue-os/ac3-surround/asoundrc}"
    # The candidate config is tested with HOME pointed at the state dir, so the user's real
    # ~/.asoundrc is only written to once the test tone has been confirmed.
    CANDIDATE="${STATE_DIR}/.asoundrc"
    SINK_NAME="TV_AC3"
    # sink_properties values cannot contain spaces, so this is the name shown in KDE/GNOME audio settings.
    SINK_DESCRIPTION="TV_Surround_5.1"
    BLOCK_BEGIN="# >>> bazzite-ac3-surround >>>"
    BLOCK_END="# <<< bazzite-ac3-surround <<<"

    state_get() {
      [[ -f "${STATE_DIR}/state" ]] || return 0
      sed -n "s/^$1=//p" "${STATE_DIR}/state" | head -n1
    }

    get_status_token() {
      if systemctl --user is-enabled --quiet ac3-surround.service 2>/dev/null &&
        grep -qF -- "${BLOCK_BEGIN}" "${ASOUNDRC}" 2>/dev/null; then
        echo "enable"
      else
        echo "disable"
      fi
    }

    # PulseAudio modules that own our ALSA device, including ones created by hand or by the older guide.
    a52_module_indexes() {
      pactl list short modules 2>/dev/null |
        grep -E "module-alsa-sink.*(sink_name=${SINK_NAME}|device=a52_safe)" |
        cut -f1
    }

    # Stop everything that may be holding the HDMI PCM: our unit, the older guide's units, and any sink they loaded.
    PREVIOUS_UNITS=()

    stop_services() {
      local unit idx
      PREVIOUS_UNITS=()
      for unit in ac3-surround.service ac3-keepalive.service ac3.service; do
        if systemctl --user is-active --quiet "${unit}" 2>/dev/null; then
          PREVIOUS_UNITS+=("${unit}")
        fi
        systemctl --user stop "${unit}" >/dev/null 2>&1 || true
      done
      while read -r idx; do
        pactl unload-module "${idx}" >/dev/null 2>&1 || true
      done < <(a52_module_indexes)
      return 0
    }

    # Bring back whatever was running before an aborted run, so aborting never leaves the TV silent.
    restore_services() {
      [[ ${#PREVIOUS_UNITS[@]} -eq 0 ]] && return 0
      systemctl --user start "${PREVIOUS_UNITS[@]}" >/dev/null 2>&1 || true
    }

    # "hw:CARD=id,DEV=n" survives card indices shuffling between reboots, but only if the card id is unambiguous.
    alsa_device_name() {
      local card="$1" id="$2" dev="$3"
      if [[ "${id}" =~ ^[A-Za-z0-9_-]+$ && "$(grep -c "\[${id} *\]" /proc/asound/cards 2>/dev/null)" -eq 1 ]]; then
        printf 'hw:CARD=%s,DEV=%s' "${id}" "${dev}"
      else
        printf 'hw:%s,%s' "${card}" "${dev}"
      fi
    }

    alsa_card_index() {
      local device="$1"
      if [[ "${device}" =~ ^hw:([0-9]+)(,|$) ]]; then
        printf '%s' "${BASH_REMATCH[1]}"
        return 0
      fi
      if [[ "${device}" =~ ^hw:CARD=([A-Za-z0-9_-]+) ]]; then
        local id="${BASH_REMATCH[1]}"
        aplay -l 2>/dev/null | sed -n 's/^card \([0-9][0-9]*\): \([^ ]*\) .*/\1 \2/p' |
          awk -v id="${id}" '$2 == id { print $1; exit }'
      fi
    }

    pipewire_card_for_alsa_index() {
      [[ -z "$1" ]] && return 0
      pactl -f json list cards 2>/dev/null |
        jq -r --arg i "$1" '.[] | select((.properties["alsa.card"] // "") == $i) | .name' 2>/dev/null |
        head -n1 || true
    }

    # Every HDMI/DisplayPort PCM in ALSA: card index, card id, device, pcm name (which includes the display's name).
    hdmi_outputs() {
      aplay -l 2>/dev/null |
        sed -n 's/^card \([0-9][0-9]*\): \([^ ]*\) \[\([^]]*\)\], device \([0-9][0-9]*\): \(.*\)$/\1\t\2\t\4\t\5/p' |
        awk -F'\t' 'tolower($4) ~ /hdmi|displayport/'
    }

    # Sets SLAVE_PCM (the ALSA device to encode into) and SLAVE_CARD (its card index, used for the PipeWire card lookup).
    choose_output() {
      local card id dev pcm_name slave choice i
      local -a menu=() slaves=() cards=()
      while IFS=$'\t' read -r card id dev pcm_name; do
        [[ -z "${card}" ]] && continue
        slave="$(alsa_device_name "${card}" "${id}" "${dev}")"
        menu+=("${pcm_name} — ${slave}")
        slaves+=("${slave}")
        cards+=("${card}")
      done < <(hdmi_outputs)

      if [[ ${#menu[@]} -eq 0 ]]; then
        echo "${yellow}No HDMI or DisplayPort audio output was found.${normal}"
        echo "Make sure the TV or AV receiver is connected and switched on."
      fi
      menu+=("Enter an ALSA device name manually" "Exit without changes")

      choice="$(ugum choose --header "Select the HDMI output connected to your TV or AV receiver" "${menu[@]}")" || return 1
      [[ -z "${choice}" || "${choice}" == "Exit without changes" ]] && return 1
      if [[ "${choice}" == "Enter an ALSA device name manually" ]]; then
        choice="$(ugum input --header "ALSA device to use (see 'aplay -l')" --placeholder "hw:1,9 or hw:CARD=HDMI,DEV=9")" || return 1
        if [[ -z "${choice}" || ! "${choice}" =~ ^[A-Za-z0-9_:,.=-]+$ ]]; then
          echo "${red}'${choice}' does not look like an ALSA device name.${normal}"
          return 1
        fi
        SLAVE_PCM="${choice}"
        SLAVE_CARD="$(alsa_card_index "${choice}")"
        return 0
      fi
      for i in "${!slaves[@]}"; do
        if [[ "${menu[$i]}" == "${choice}" ]]; then
          SLAVE_PCM="${slaves[$i]}"
          SLAVE_CARD="${cards[$i]}"
          return 0
        fi
      done
      return 1
    }

    write_candidate() {
      mkdir -p "${STATE_DIR}"
      sed "s|@SLAVE_PCM@|${SLAVE_PCM}|" "${TEMPLATE}" > "${CANDIDATE}"
    }

    # Returns 0 when the output is confirmed (or the test was skipped), 1 when it failed,
    # and 2 when the user backed out — so callers can tell "wrong device" from "changed my mind".
    test_output() {
      local output choice
      echo ""
      echo "${bold}Next: a test tone in each of the six speakers, one after another.${normal}"
      echo "It plays at full digital volume for about 15 seconds, so turn the TV or receiver down first."
      choice="$(ugum choose --header "Test ${SLAVE_PCM}?" "Play the test tone" "Skip the test and enable anyway" "Cancel")" || return 2
      case "${choice}" in
        "Play the test tone") ;;
        "Skip the test and enable anyway") return 0 ;;
        *) return 2 ;;
      esac

      if ! output="$(HOME="${STATE_DIR}" timeout 60 speaker-test -D a52_safe -c 6 -r 48000 -t sine -l 1 2>&1)"; then
        echo "${red}The AC3 device could not be opened:${normal}"
        printf '%s\n' "${output}" | tail -n 4
        return 1
      fi
      ugum confirm "Did you hear the test tone from every speaker?"
    }

    # Copy the confirmed candidate into the real configuration, replacing the block from any earlier run.
    commit_asoundrc() {
      local tmp
      tmp="$(mktemp)"
      if [[ -f "${ASOUNDRC}" ]]; then
        awk -v b="${BLOCK_BEGIN}" -v e="${BLOCK_END}" '$0==b{s=1;next} $0==e{s=0;next} !s{print}' "${ASOUNDRC}" > "${tmp}"
      else
        touch "${tmp}"
      fi
      [[ -s "${tmp}" ]] && echo "" >> "${tmp}"
      cat "${CANDIDATE}" >> "${tmp}"
      mv "${tmp}" "${ASOUNDRC}"
    }

    # Remove our block; delete the file entirely if it contained nothing else.
    remove_asoundrc_block() {
      [[ -f "${ASOUNDRC}" ]] || return 0
      local tmp
      tmp="$(mktemp)"
      awk -v b="${BLOCK_BEGIN}" -v e="${BLOCK_END}" '$0==b{s=1;next} $0==e{s=0;next} !s{print}' "${ASOUNDRC}" > "${tmp}"
      if [[ -s "${tmp}" ]]; then
        mv "${tmp}" "${ASOUNDRC}"
      else
        rm -f "${tmp}" "${ASOUNDRC}"
      fi
    }

    # Best usable output profile for a card, for when the original one is unknown.
    card_output_profile() {
      pactl -f json list cards 2>/dev/null | jq -r --arg c "$1" '
        .[] | select(.name == $c) | .profiles
        | to_entries
        | map(select(.key != "off" and (.value.available // true) and ((.value.sinks // 0) > 0)))
        | sort_by(.value.priority) | reverse | (.[0].key // "off")' || true
    }

    # Work out which PipeWire card the unit has to keep off, so it cannot fight the encoder for the device.
    # Sets RELEASE_CARD (empty when the card should be left alone) and RELEASE_FROM (what to restore on disable).
    plan_release() {
      RELEASE_CARD=""
      RELEASE_FROM=""
      local card_index="${SLAVE_CARD:-$(alsa_card_index "${SLAVE_PCM}")}"
      [[ -z "${card_index}" ]] && return 0
      local card current
      # Look the card up by its ALSA card index, which works even while its profile is off.
      card="$(pipewire_card_for_alsa_index "${card_index}")"
      [[ -z "${card}" ]] && return 0
      current="$(pactl -f json list cards 2>/dev/null | jq -r --arg c "${card}" '.[] | select(.name == $c) | .active_profile // empty')" || true
      [[ -z "${current}" ]] && return 0
      RELEASE_FROM="${current}"
      # Only a card whose outputs are all HDMI/DP can be switched off safely; on cards shared with
      # speakers, the silence stream wins the device instead.
      if [[ "${current}" == "off" ]] || pactl -f json list cards 2>/dev/null |
        jq -e --arg c "${card}" '[.[] | select(.name == $c) | .profiles | keys[]
          | select((startswith("output:")) and ((test("hdmi|displayport"; "i")) | not))] | length == 0' >/dev/null; then
        RELEASE_CARD="${card}"
      fi
    }

    do_enable() {
      local a52_module="" candidate original_card original_profile legacy input rc previous_sink
      for candidate in /usr/lib64/alsa-lib/libasound_module_pcm_a52.so /usr/lib/alsa-lib/libasound_module_pcm_a52.so; do
        [[ -e "${candidate}" ]] && a52_module="${candidate}" && break
      done
      if [[ -z "${a52_module}" ]]; then
        echo "${red}The ALSA AC3 plugin (alsa-plugins-a52) is missing from this image.${normal}"
        echo "Update Bazzite with 'ujust update' or the Bazzite Updater, then try again."
        return 1
      fi
      if [[ ! -f "${TEMPLATE}" ]]; then
        echo "${red}The AC3 configuration template '${TEMPLATE}' is missing.${normal}"
        echo "It ships in newer Bazzite images; update, or set AC3_SURROUND_TEMPLATE to a copy."
        return 1
      fi
      if ! systemctl --user cat ac3-surround.service >/dev/null 2>&1; then
        echo "${red}The 'ac3-surround.service' user unit is missing.${normal}"
        echo "It ships in newer Bazzite images; update Bazzite and try again."
        return 1
      fi
      # paplay (pulseaudio-utils) feeds the sink and speaker-test (alsa-utils) plays the test tone;
      # both come from the base image, so a missing one means the image regressed.
      for tool in paplay speaker-test; do
        if ! command -v "${tool}" >/dev/null 2>&1; then
          echo "${red}The '${tool}' command is missing from this image.${normal}"
          echo "Please report this at https://github.com/ublue-os/bazzite/issues"
          return 1
        fi
      done

      previous_sink="$(pactl get-default-sink 2>/dev/null)"
      mkdir -p "${STATE_DIR}"
      echo "Stopping any existing AC3 surround setup..."
      stop_services

      while :; do
        SLAVE_PCM=""
        SLAVE_CARD=""
        if ! choose_output; then
          restore_services
          echo "No changes were made."
          return 1
        fi
        write_candidate
        rc=0
        test_output || rc=$?
        if [[ "${rc}" -eq 2 ]]; then
          restore_services
          echo "No changes were made."
          return 1
        elif [[ "${rc}" -eq 0 ]]; then
          break
        elif ! ugum confirm "Try a different HDMI output?"; then
          restore_services
          echo "No changes were made."
          return 1
        fi
      done

      # Remember what to restore, in case this is a re-run or a takeover from the older guide.
      original_card="$(state_get original_card)"
      original_profile="$(state_get original_profile)"
      plan_release
      [[ -z "${original_card}" ]] && original_card="${RELEASE_CARD}"
      [[ -z "${original_profile}" ]] && original_profile="${RELEASE_FROM}"
      # Keep the card from an earlier run when the new one cannot be identified (manual entry).
      [[ -z "${RELEASE_CARD}" ]] && RELEASE_CARD="$(state_get AC3_CARD)"

      commit_asoundrc

      # Take over from the units from the older manual guide, so they cannot fight over the device at login.
      local -a legacy_units=()
      for legacy in "${UNIT_DIR}/ac3-keepalive.service" "${UNIT_DIR}/ac3.service"; do
        if [[ -f "${legacy}" ]]; then
          systemctl --user disable "${legacy##*/}" >/dev/null 2>&1 || true
          legacy_units+=("${legacy##*/}")
          echo "Disabled the old '${legacy##*/}' unit so it does not conflict with this setup."
        fi
      done

      {
        echo "slave_pcm=${SLAVE_PCM}"
        [[ -n "${RELEASE_CARD}" ]] && echo "AC3_CARD=${RELEASE_CARD}"
        [[ -n "${original_card}" ]] && echo "original_card=${original_card}"
        [[ -n "${original_profile}" ]] && echo "original_profile=${original_profile}"
        [[ ${#legacy_units[@]} -gt 0 ]] && echo "legacy_units=${legacy_units[*]}"
      } > "${STATE_DIR}/state"

      # The unit ships with an image update, so make sure the user manager has seen it before enabling.
      systemctl --user daemon-reload
      # A started unit is not enough: if the sink is missing, undo everything.
      if ! systemctl --user enable --now ac3-surround.service ||
        ! pactl list short sinks 2>/dev/null | grep -qE '[[:space:]]TV_AC3[[:space:]]'; then
        echo "${red}The AC3 sink could not be started.${normal}"
        echo "Run 'systemctl --user status ac3-surround.service' for details."
        echo ""
        echo "${bold}Rolling back${normal}: undoing the changes made so far."
        do_disable >/dev/null 2>&1 || true
        if [[ -n "${previous_sink}" ]]; then
          pactl set-default-sink "${previous_sink}" >/dev/null 2>&1 || true
        fi
        echo "AC3 surround is not enabled; your normal audio output is back."
        return 1
      fi

      while read -r input; do
        pactl move-sink-input "${input}" "${SINK_NAME}" >/dev/null 2>&1 || true
      done < <(pactl list short sink-inputs 2>/dev/null | awk '{print $1}')

      echo ""
      echo "${bold}AC3 5.1 surround is enabled.${normal}"
      echo "- Audio sent to '${SINK_DESCRIPTION}' is encoded as Dolby Digital 5.1 at 640 kbit/s (7.1 sources are downmixed)."
      echo "- Restart apps that were already playing audio so they move to the new output."
      echo "- In Steam, set Settings > Audio > Output to 5.1 for surround in Game Mode."
      echo "- Undo at any time with 'ujust setup-ac3-surround disable'."
    }

    do_disable() {
      echo "Removing the AC3 surround setup..."
      systemctl --user disable --now ac3-surround.service >/dev/null 2>&1 || true
      while read -r idx; do
        pactl unload-module "${idx}" >/dev/null 2>&1 || true
      done < <(a52_module_indexes)

      local card profile legacy
      # State from an older run may lack original_card; fall back to the other keys.
      card="$(state_get original_card)"
      [[ -z "${card}" ]] && card="$(state_get AC3_CARD)"
      [[ -z "${card}" ]] && card="$(pipewire_card_for_alsa_index "$(alsa_card_index "$(state_get slave_pcm)")")"
      profile="$(state_get original_profile)"
      legacy="$(state_get legacy_units)"

      if [[ -n "${card}" ]]; then
        # A manual setup we took over needs the output released again, so restore its profile verbatim.
        # Otherwise put the card's best output profile back, so the TV is not left silent.
        if [[ -z "${legacy}" ]] && [[ -z "${profile}" || "${profile}" == "off" ]]; then
          profile="$(card_output_profile "${card}")"
        fi
        if [[ -n "${profile}" ]] && pactl list short cards 2>/dev/null | awk -v n="${card}" '$2 == n { found = 1 } END { exit !found }'; then
          pactl set-card-profile "${card}" "${profile}" >/dev/null 2>&1 || true
        fi
      fi

      remove_asoundrc_block
      rm -rf "${STATE_DIR}"

      if [[ -n "${legacy}" ]]; then
        local -a legacy_units=()
        read -r -a legacy_units <<< "${legacy}"
        systemctl --user enable --now "${legacy_units[@]}" >/dev/null 2>&1 || true
        echo "Re-enabled the previous setup ('${legacy_units[*]}')."
      else
        echo "Your normal HDMI output is available again."
      fi
      echo "Restart apps that were playing audio, or reboot, to return to normal output."
    }

    OPTION="{{ ACTION }}"
    if [ "$OPTION" == "help" ]; then
      echo "Usage: ujust setup-ac3-surround <option>"
      echo "  <option>: Specify the quick option to skip the prompt"
      echo "  Use 'status' to print the current portal token"
      echo "  Use 'enable' to encode all audio as Dolby Digital 5.1 (AC3) over HDMI"
      echo "  Use 'disable' to remove the AC3 sink and restore normal HDMI audio"
      echo "  Based on Basso's guide: https://gist.github.com/basso/04cbdc9cad5629f2ae83a941875c4ad5"
      exit 0
    elif [ "$OPTION" == "status" ]; then
      get_status_token
      exit 0
    elif [ "$OPTION" == "" ]; then
      echo "${bold}AC3 5.1 surround over HDMI${normal}"
      echo "Encodes all audio as Dolby Digital 5.1 and sends it to the HDMI output,"
      echo "for TVs and AV receivers that only accept stereo PCM over HDMI ARC/eARC."
      if [[ "$(get_status_token)" == "enable" ]]; then
        echo "Current status: Enabled"
      else
        echo "Current status: Disabled"
      fi
      echo ""
      OPTION=$(ugum choose "Enable AC3 5.1 Surround" "Disable AC3 5.1 Surround" "Exit without changes") || true
    fi

    if [[ "${OPTION,,}" =~ ^enable ]]; then
      do_enable
    elif [[ "${OPTION,,}" =~ ^disable ]]; then
      do_disable
    fi

# Restart PipeWire
[group("audio")]
restart-pipewire:
    echo "Restarting PipeWire..."
    systemctl --user restart pipewire.service

# Setup and configure virtualization
[group("virtualization")]
setup-virtualization ACTION="":
    #!/usr/bin/bash
    source /usr/lib/ujust/ujust.sh
    if [[ $(id -u) -eq 0 ]]; then
      echo "Please do not run this command as root"
      exit 1
    fi
    # Check if we are running on a Steam Deck
    if /usr/libexec/hwsupport/valve-hardware; then
      echo "${red}${b}WARNING${n}: Virtualization is not properly supported on Steam Deck by Valve"
      echo "Use at your own risk and performance may not be ideal."
    fi
    OPTION={{ ACTION }}
    if [ "$OPTION" == "help" ]; then
      echo "Usage: ujust setup-virtualization <option>"
      echo "  <option>: Specify the quick option to skip the prompt"
      echo "  Use 'virt-on' to select Enable Virtualization"
      echo "  Use 'virt-off' to select Disable Virtualization"
      exit 0
    elif [ "$OPTION" == "" ]; then
      echo "${bold}Virtualization Setup${normal}"
      echo "NOTE: Enabling Virtualization will install the virt-manager flatpak and set kernel args"
      OPTION=$(Choose \
        "Enable Virtualization" \
        "Disable Virtualization" \
      )
    fi
    if [[ "${OPTION,,}" =~ (^enable[[:space:]]virtualization|virt-on) ]]; then
        if [ "$(systemctl is-enabled libvirtd.service)" == "disabled" ]; then
          echo "${b}libvirtd${n} service is ${red}disabled${n}!"
          echo "${green}enabling${n} and starting libvirtd"
          echo "If virt-manager says libvirtd.sock is not available after a big update, re-run this command."
          sudo systemctl enable --now libvirtd 2> /dev/null
        fi
        FLATPAKS_TO_INSTALL=()
        if ! flatpak info --system org.virt_manager.virt-manager 1>/dev/null 2>&1; then
          FLATPAKS_TO_INSTALL+=(org.virt_manager.virt-manager)
        fi
        if ! flatpak info --system org.virt_manager.virt_manager.Extension.Qemu 1>/dev/null 2>&1; then
          FLATPAKS_TO_INSTALL+=(org.virt_manager.virt_manager.Extension.Qemu)
        fi
        if [ ${#FLATPAKS_TO_INSTALL[@]} -gt 0 ]; then
          echo "Installing virt-manager and QEMU extension..."
          flatpak install --system --assumeyes flathub "${FLATPAKS_TO_INSTALL[@]}"
          rpm-ostree kargs \
          --append-if-missing="kvm.ignore_msrs=1" \
          --append-if-missing="kvm.report_ignored_msrs=0"
          echo "Making sure swtpm will work"
          if [ ! -d "/var/lib/swtpm-localca" ]; then
            sudo mkdir /var/lib/swtpm-localca
          fi
          sudo chown tss /var/lib/swtpm-localca
          sudo restorecon -rv /var/lib/libvirt
          sudo restorecon -rv /var/log/libvirt
          sudo systemctl enable bazzite-libvirtd-setup.service \
            && echo "libvirtd will be enabled at next reboot"
          echo 'Please reboot to apply changes'
        fi
        if ! getent group libvirt 1>/dev/null; then
          sudo groupadd --system libvirt
        fi
        sudo usermod -aG libvirt $USER
    elif [[ "${OPTION,,}" =~ (^disable[[:space:]]virtualization|virt-off) ]]; then
      if [ "$(systemctl is-enabled libvirtd.service)" == "enabled" ]; then
        echo "${red}Disabling${n} libvirtd before removal"
        sudo systemctl disable --now libvirtd 2> /dev/null
      fi
      if [ "$(systemctl is-enabled bazzite-libvirtd-setup.service)" == "enabled" ]; then
        echo "${red}Disabling${n} bazzite-libvirtd-setup"
        sudo systemctl disable --now bazzite-libvirtd-setup.service 2> /dev/null
      fi
      echo "Removing virt-manager..."
      if flatpak info --system org.virt_manager.virt-manager 1>/dev/null 2>&1; then
        flatpak uninstall --system --assumeyes org.virt_manager.virt-manager
      fi
      if flatpak info --system org.virt_manager.virt_manager.Extension.Qemu 1>/dev/null 2>&1; then
        flatpak uninstall --system --assumeyes org.virt_manager.virt_manager.Extension.Qemu
      fi
      rpm-ostree kargs \
      --delete-if-present="kvm.ignore_msrs=1" \
      --delete-if-present="kvm.report_ignored_msrs=0"
      echo 'Please reboot to apply changes'
    fi

# Manage input remapper feature on non-desktop images. Options: status | enable | disable
restore-input-remapper ACTION="":
    #!/usr/bin/bash
    source /usr/lib/ujust/ujust.sh
    DESKTOP_FILE="$HOME/.local/share/applications/input-remapper-gtk.desktop"
    AUTOSTART_FILE="$HOME/.config/autostart/input-remapper-autoload.desktop"
    get_status_token() {
        if systemctl is-enabled --quiet input-remapper.service && [[ -f "$DESKTOP_FILE" ]]; then
            echo "enable"
        else
            echo "disable"
        fi
    }
    get_current_status() {
        if [[ "$(get_status_token)" == "enable" ]]; then
            echo "Enabled"
        else
            echo "Disabled"
        fi
    }
    enable_input_remapper() {
        systemctl enable --now input-remapper.service
        mkdir -p "$HOME/.local/share/applications" "$HOME/.config/autostart"
        cp /usr/share/applications/input-remapper-gtk.desktop "$DESKTOP_FILE"
        sed -i '/NoDisplay=true/d' "$DESKTOP_FILE"
        if [[ -f /etc/xdg/autostart/input-remapper-autoload.desktop ]]; then
            cp /etc/xdg/autostart/input-remapper-autoload.desktop "$AUTOSTART_FILE"
            sed -i '/Hidden=true/d' "$AUTOSTART_FILE"
        fi
        echo "Input Remapper has been enabled."
    }
    disable_input_remapper() {
        systemctl disable --now input-remapper.service
        rm -f "$DESKTOP_FILE" "$AUTOSTART_FILE"
        echo "Input Remapper has been disabled."
    }
    OPTION="{{ ACTION }}"
    if [[ "$OPTION" == "help" ]]; then
        echo "Usage: ujust restore-input-remapper <option>"
        echo "  <option>: Specify the quick option to skip the prompt"
        echo "  Use 'status' to print the current portal token"
        echo "  Use 'enable' to enable Input Remapper"
        echo "  Use 'disable' to disable Input Remapper"
        exit 0
    elif [[ "$OPTION" == "status" ]]; then
        get_status_token
        exit 0
    elif [[ "$OPTION" == "enable" ]]; then
        enable_input_remapper
        exit 0
    elif [[ "$OPTION" == "disable" ]]; then
        disable_input_remapper
        exit 0
    elif [[ -z "$OPTION" ]]; then
        current_status=$(get_current_status)
        echo "${bold}Input Remapper${normal}"
        echo "Current status: $current_status"
        OPTION=$(ugum choose "Enable" "Disable" "Exit without changes")
        case "$OPTION" in
            "Enable")
                enable_input_remapper
                ;;
            "Disable")
                disable_input_remapper
                ;;
            *)
                echo "No changes made."
                ;;
        esac
        exit 0
    fi

# Adds a script in Steam to boot Windows which is useful for dual-boot setups
[group("system")]
setup-boot-windows-steam:
    echo "Making efibootmgr -n usable without sudo password"
    echo "%wheel ALL=(root) NOPASSWD: /usr/sbin/efibootmgr" | sudo tee /etc/sudoers.d/efibootmgr-config
    echo "Adding /usr/bin/boot-windows as a Non-steam game"
    touch /tmp/addnonsteamgamefile
    steam "steam://addnonsteamgame/%2Fusr%2Fbin%2Fboot-windows"

# Set up LSFG-VK V2. This enables Lossless Scaling frame generation on Linux. Be sure to also install Lossless Scaling through Steam.
get-lsfg ACTION="prompt":
    #!/usr/bin/bash
    source /usr/lib/ujust/ujust.sh

    function get_current_status() {
        # Current LSFG-VK V2 installation
        if [[ -f "$HOME/.local/lib/liblsfg-vk-layer.so" ]] && \
           [[ -f "$HOME/.local/share/vulkan/implicit_layer.d/VkLayer_LSFGVK_frame_generation.json" ]]; then
            echo "${green}${bold}LSFG-VK V2 Installed${normal}"

        # Legacy system-wide installation
        elif [[ -f "/usr/local/lib/liblsfg-vk.so" ]] && \
             [[ -f "/usr/local/share/vulkan/implicit_layer.d/VkLayer_LS_frame_generation.json" ]]; then
            echo "${yellow}${bold}LSFG-VK V2 Not Installed (legacy installation detected)${normal}"

        # Legacy per-user installation
        elif [[ -f "$HOME/.local/lib/liblsfg-vk.so" ]] && \
             [[ -f "$HOME/.local/share/vulkan/implicit_layer.d/VkLayer_LS_frame_generation.json" ]]; then
            echo "${yellow}${bold}LSFG-VK V2 Not Installed (legacy installation detected)${normal}"
        else
            echo "${red}${bold}LSFG-VK V2 Not Installed${normal}"
        fi
    }

    function get_status_token() {
        # Preserve existing status-token behavior
        if [[ -f "$HOME/.local/lib/liblsfg-vk-layer.so" ]] && \
           [[ -f "$HOME/.local/share/vulkan/implicit_layer.d/VkLayer_LSFGVK_frame_generation.json" ]]; then
            echo "install"
        elif [[ -f "/usr/local/lib/liblsfg-vk.so" ]] && \
             [[ -f "/usr/local/share/vulkan/implicit_layer.d/VkLayer_LS_frame_generation.json" ]]; then
            echo "install"
        elif [[ -f "$HOME/.local/lib/liblsfg-vk.so" ]] && \
             [[ -f "$HOME/.local/share/vulkan/implicit_layer.d/VkLayer_LS_frame_generation.json" ]]; then
            echo "install"
        else
            echo "uninstall"
        fi
    }

    function remove_current_files() {
        rm -f \
            "$HOME/.local/bin/lsfg-vk-cli" \
            "$HOME/.local/bin/lsfg-vk-ui" \
            "$HOME/.local/lib/liblsfg-vk-layer.x86.so" \
            "$HOME/.local/lib/liblsfg-vk-layer.so" \
            "$HOME/.local/share/applications/gay.pancake.lsfg-vk-ui.desktop" \
            "$HOME/.local/share/icons/hicolor/256x256/apps/gay.pancake.lsfg-vk-ui.png" \
            "$HOME/.local/share/vulkan/implicit_layer.d/VkLayer_LSFGVK_frame_generation.x86.json" \
            "$HOME/.local/share/vulkan/implicit_layer.d/VkLayer_LSFGVK_frame_generation.json"
    }

    function remove_legacy_files() {
        # Remove legacy per-user installation
        rm -f \
            "$HOME/.local/lib/liblsfg-vk.so" \
            "$HOME/.local/share/vulkan/implicit_layer.d/VkLayer_LS_frame_generation.json" \
            "$HOME/.local/bin/lsfg-vk" \
            "$HOME/Desktop/lsfg-vk-ui.desktop"

        # Only request sudo if a legacy system-wide installation exists
        if [[ -f "/usr/local/lib/liblsfg-vk.so" ]] || \
           [[ -f "/usr/local/share/vulkan/implicit_layer.d/VkLayer_LS_frame_generation.json" ]] || \
           [[ -f "/usr/local/bin/lsfg-vk-ui" ]] || \
           [[ -f "/usr/local/share/applications/lsfg-vk-ui.desktop" ]] || \
           [[ -f "/usr/local/share/icons/hicolor/256x256/apps/gay.pancake.lsfg-vk-ui.png" ]]; then

            echo "Preparing for LSFG-VK V2 by removing the legacy installation..."

            sudo rm -f \
                "/usr/local/lib/liblsfg-vk.so" \
                "/usr/local/share/vulkan/implicit_layer.d/VkLayer_LS_frame_generation.json" \
                "/usr/local/bin/lsfg-vk-ui" \
                "/usr/local/share/applications/lsfg-vk-ui.desktop" \
                "/usr/local/share/icons/hicolor/256x256/apps/gay.pancake.lsfg-vk-ui.png"
        fi
    }

    function refresh_app_menu() {
        if command -v kbuildsycoca6 >/dev/null 2>&1; then
            kbuildsycoca6 --noincremental >/dev/null 2>&1
        fi
    }

    OPTION="{{ ACTION }}"

    case "${OPTION,,}" in
        prompt)
            current_status=$(get_current_status)
            echo "${bold}LSFG-VK V2${normal} enables Lossless Scaling frame generation on Linux."
            echo "Below you can install or remove ${bold}LSFG-VK V2${normal}."
            echo "Current status: $current_status"

            CHOICE=$(ugum choose \
                "Install LSFG-VK V2" \
                "Uninstall LSFG-VK V2" \
                "Exit without changes")

            case "$CHOICE" in
                "Install LSFG-VK V2")
                    OPTION="install"
                    ;;
                "Uninstall LSFG-VK V2")
                    OPTION="uninstall"
                    ;;
                "Exit without changes")
                    OPTION="exit"
                    ;;
                *)
                    echo "No changes made. Exiting..."
                    exit 0
                    ;;
            esac
            ;;

        help)
            echo "Usage: just get-lsfg <option>"
            echo "  <option>: Specify an action - 'install' or 'uninstall'"
            echo "  Use 'install' to install LSFG-VK V2."
            echo "  Use 'uninstall' to remove LSFG-VK V2."
            exit 0
            ;;

        status)
            get_status_token
            exit 0
            ;;
    esac

    case "${OPTION,,}" in
        install|"install lsfg-vk"|"install lsfg-vk v2")
            echo "Installing LSFG-VK V2..."
            echo "Downloading latest LSFG-VK V2 release..."

            BUILDS_URL="https://builds.lsfg-vk.dev/"

            # Find the stable build identified by upstream as "Latest release".
            RELEASE_PATH=$(
                timeout 30 curl -fsSL "$BUILDS_URL" |
                    grep 'Latest release (' |
                    sed -n 's/.*href="\([^"]*\.tar\.xz\)".*/\1/p' |
                    head -n 1
            )

            if [ -z "$RELEASE_PATH" ]; then
                echo "Failed to find the latest LSFG-VK V2 release. Exiting..."
                exit 1
            fi

            if [[ "$RELEASE_PATH" =~ ^https?:// ]]; then
                DOWNLOAD_URL="$RELEASE_PATH"
            else
                DOWNLOAD_URL="${BUILDS_URL}${RELEASE_PATH#./}"
            fi

            TEMP_DIR=$(mktemp -d)

            if [ -z "$TEMP_DIR" ] || [ ! -d "$TEMP_DIR" ]; then
                echo "Failed to create temporary directory. Exiting..."
                exit 1
            fi

            trap 'rm -rf "$TEMP_DIR"' EXIT

            ARCHIVE="$TEMP_DIR/lsfg-vk.tar.xz"

            if ! timeout 60 curl -fL "$DOWNLOAD_URL" -o "$ARCHIVE"; then
                echo "LSFG-VK V2 download failed or timed out!"
                exit 1
            fi

            # Verify this is a V2 archive before touching the existing installation.
            if ! tar -tf "$ARCHIVE" | grep -q 'lib/liblsfg-vk-layer.so' || \
               ! tar -tf "$ARCHIVE" | grep -q 'share/vulkan/implicit_layer.d/VkLayer_LSFGVK_frame_generation.json'; then
                echo "Downloaded archive does not contain the expected LSFG-VK V2 files. Exiting..."
                exit 1
            fi

            # Ensure upgrades/reinstalls do not leave stale files behind.
            remove_current_files
            remove_legacy_files

            echo "Installing LSFG-VK V2 to ~/.local..."
            mkdir -p "$HOME/.local"

            if ! tar -xf "$ARCHIVE" -C "$HOME/.local"; then
                echo "LSFG-VK V2 installation failed!"
                exit 1
            fi

            # Verify the primary Vulkan layer files were installed.
            if [[ ! -f "$HOME/.local/lib/liblsfg-vk-layer.so" ]] || \
               [[ ! -f "$HOME/.local/share/vulkan/implicit_layer.d/VkLayer_LSFGVK_frame_generation.json" ]]; then
                echo "LSFG-VK V2 installation failed: expected files were not found."
                exit 1
            fi

            rm -rf "$TEMP_DIR"
            trap - EXIT

            refresh_app_menu

            echo "LSFG-VK V2 installed successfully!"
            echo
            echo "The LSFG-VK V2 UI is now available in your applications menu."
            echo "Please ensure Lossless Scaling is installed through Steam."
            ;;

        uninstall|"uninstall lsfg-vk"|"uninstall lsfg-vk v2")
            echo "Uninstalling LSFG-VK V2..."

            remove_current_files
            remove_legacy_files

            refresh_app_menu

            echo "LSFG-VK V2 uninstalled successfully!"
            ;;

        exit|"exit without changes")
            echo "No changes made. Exiting..."
            exit 0
            ;;

        *)
            echo "Invalid option. Exiting..."
            exit 1
            ;;
    esac

# Add various video and game streaming services to Steam
[group("gaming")]
get-media-app service="":
    #!/usr/bin/bash
    # Load ugum for interactive menu
    source /usr/lib/ujust/ujust.sh
    # Function to install StreamingServiceLauncher
    install_launcher() {
        echo "Installing StreamingServiceLauncher..."
        # Create necessary directories
        mkdir -p "$HOME/.local/bin"
        mkdir -p "$HOME/Applications"
        # Clean up any old versions
        rm -f "$HOME/.local/bin/StreamingServiceLauncher.AppImage"
        rm -f "$HOME/Applications/StreamingServiceLauncher.AppImage"
        rm -f "$HOME/.local/bin/streaming-service-launcher"
        # Download latest release
        RELEASE_URL="https://api.github.com/repos/aarron-lee/StreamingServiceLauncher/releases/latest"
        wget -q $(curl -s $RELEASE_URL | jq -r ".assets[] | select(.name | test(\".*AppImage\")) | .browser_download_url") \
            -O "$HOME/Applications/StreamingServiceLauncher.AppImage"
        # Create launcher script
        echo "#!/bin/bash" > "$HOME/.local/bin/streaming-service-launcher"
        echo "\"$HOME/Applications/StreamingServiceLauncher.AppImage\" --appname=\$1 --no-sandbox" >> "$HOME/.local/bin/streaming-service-launcher"
        # Make executables
        chmod +x "$HOME/Applications/StreamingServiceLauncher.AppImage"
        chmod +x "$HOME/.local/bin/streaming-service-launcher"
        if [ ! -f "$HOME/Applications/StreamingServiceLauncher.AppImage" ]; then
            echo "Installation failed"
            exit 1
        fi
        echo "Installation completed successfully"
    }
    # Check for StreamingServiceLauncher and install if needed
    [ ! -f "$HOME/Applications/StreamingServiceLauncher.AppImage" ] && install_launcher
    notify_shortcut_added() {
        local service_name="$1"
        if command -v notify-send >/dev/null 2>&1; then
            notify-send --app-name=Bazzite \
                "Steam shortcut added" \
                "$service_name is now available in your Steam library."
        fi
    }
    # Create scripts directory
    mkdir -p "$HOME/Applications/streaming_scripts"
    # Display menu
    if [ -n "{{ service }}" ]; then
        CHOICE="{{ service }}"
    else
        echo -e "\n${bold}Select a streaming service to add to Steam:${normal}"
        CHOICE=$(ugum choose \
            "YouTube" \
            "Netflix" \
            "Amazon Luna" \
            "Disney Plus" \
            "Amazon Prime Video" \
            "Apple TV" \
            "Curiosity Stream" \
            "Crunchyroll" \
            "GeForce Now" \
            "HBO Max" \
            "Hulu" \
            "Plex HTPC" \
            "Jellyfin Media Player" \
            "Paramount Plus" \
            "Peacock" \
            "Sling TV" \
            "Spotify" \
            "Vimeo" \
            "Xbox Cloud Gaming" \
            "YouTube Music" \
            "YouTube TV" \
            "Exit")
    fi
    # Exit early if user chose to exit
    [ "$CHOICE" = "Exit" ] && { echo "Exiting..."; exit 0; }
    # Create webapp script and add to Steam
    create_script() {
        local script_path="$HOME/Applications/streaming_scripts/$1"
        echo "#!/bin/bash" > "$script_path"
        echo "\"$HOME/.local/bin/streaming-service-launcher\" \"$2\"" >> "$script_path"
        chmod +x "$script_path"
        if steamos-add-to-steam "$script_path"; then
            notify_shortcut_added "$CHOICE"
            echo "Added $CHOICE to Steam successfully!"
        else
            echo "Failed to add $CHOICE to Steam." >&2
            return 1
        fi
    }
    install_vacuumtube() {
        local installed=false
        if grep -q 'rocks.shy.VacuumTube' <<< $(flatpak list); then
            echo "VacuumTube is already installed"
            installed=true
        else
            echo "Installing VacuumTube..."
            if flatpak install --system -y flathub rocks.shy.VacuumTube; then
                echo "VacuumTube installed successfully"
                installed=true
            else
                echo "Failed to install VacuumTube. Please try installing manually with:"
                echo "flatpak install --system flathub rocks.shy.VacuumTube"
            fi
        fi
        # Only proceed with Steam integration if installation was successful
        if [ "$installed" = true ]; then
            # Create launcher script for Steam
            local script_path="$HOME/Applications/streaming_scripts/Youtube"
            echo "#!/bin/bash" > "$script_path"
            echo "flatpak run rocks.shy.VacuumTube" >> "$script_path"
            chmod +x "$script_path"
            # Add to Steam
            steamos-add-to-steam "$script_path"
            echo "Added VacuumTube to Steam successfully!"
        else
            echo "Skipping Steam integration due to installation failure."
        fi
    }
    install_crunchyroll() {
        if grep -q 'it.mijorus.gearlever' <<< $(flatpak list); then
            wget \
                $(curl -s https://api.github.com/repos/aarron-lee/crunchyroll-linux/releases/latest | \
                jq -r ".assets[] | select(.name | test(\".*AppImage\")) | .browser_download_url") \
                -O $HOME/Downloads/Crunchyroll.AppImage
            chmod +x $HOME/Downloads/Crunchyroll.AppImage
            flatpak run it.mijorus.gearlever $HOME/Downloads/Crunchyroll.AppImage
        else
            wget \
                $(curl -s https://api.github.com/repos/aarron-lee/crunchyroll-linux/releases/latest | \
                jq -r ".assets[] | select(.name | test(\".*AppImage\")) | .browser_download_url") \
                -O $HOME/Desktop/Crunchyroll.AppImage
            chmod +x $HOME/Desktop/Crunchyroll.AppImage
        fi
    }
    install_plex_htpc(){
        local installed=false
        if grep -q 'tv.plex.PlexHTPC' <<< $(flatpak list); then
            echo "Plex HTPC is already installed"
            installed=true
        else
            echo "Installing Plex HTPC..."
            if flatpak install --system -y tv.plex.PlexHTPC; then
                echo "Plex HTPC installed successfully"
                installed=true
            else
                echo "Failed to install Plex HTPC. Please try installing manually with:"
                echo "flatpak install --system tv.plex.PlexHTPC"
            fi
        fi
        # Only proceed with Steam integration if installation was successful
        if [ "$installed" = true ]; then
            # Create launcher script for Steam
            local script_path="$HOME/Applications/streaming_scripts/plex-htpc"
            echo "#!/bin/bash" > "$script_path"
            echo "flatpak run tv.plex.PlexHTPC" >> "$script_path"
            chmod +x "$script_path"
            # Add to Steam
            steamos-add-to-steam "$script_path"
            echo "Added Plex HTPC to Steam successfully!"
        else
            echo "Skipping Steam integration due to installation failure."
        fi
    }
    install_jellyfin_media_player() {
        local installed=false
        if grep -q 'org.jellyfin.JellyfinDesktop' <<< $(flatpak list); then
            echo "Jellyfin Media Player is already installed"
            installed=true
        else
            echo "Installing Jellyfin Media Player..."
            if flatpak install --system -y org.jellyfin.JellyfinDesktop; then
                echo "Jellyfin Media Player installed successfully"
                installed=true
            else
                echo "Failed to install Jellyfin Media Player. Please try installing manually with:"
                echo "flatpak install --system org.jellyfin.JellyfinDesktop"
            fi
        fi
        # Only proceed with Steam integration if installation was successful
        if [ "$installed" = true ]; then
            # Create launcher script for Steam
            local script_path="$HOME/Applications/streaming_scripts/jellyfin-media-player"
            echo "#!/bin/bash" > "$script_path"
            echo "flatpak run org.jellyfin.JellyfinDesktop" >> "$script_path"
            chmod +x "$script_path"
            # Add to Steam
            steamos-add-to-steam "$script_path"
            echo "Added Jellyfin Media Player to Steam successfully!"
        else
            echo "Skipping Steam integration due to installation failure."
        fi
    }
    # Commenting out for now as GeForce NOW native app is borked on non steam deck devices, even those running SteamOS.
    # install_geforce_now() {
    #     local installed=false
    #     if grep -q 'com.nvidia.geforcenow' <<< $(flatpak list); then
    #         echo "GeForce NOW is already installed"
    #         installed=true
    #     else
    #         echo "Installing GeForce NOW..."
    #         # Add the NVIDIA GeForce NOW Flatpak repository if not already added
    #         flatpak remote-add --system --if-not-exists GeForceNOW https://international.download.nvidia.com/GFNLinux/flatpak/geforcenow.flatpakrepo
    #         if flatpak install -y --system GeForceNOW com.nvidia.geforcenow; then
    #             echo "GeForce NOW installed successfully"
    #             installed=true
    #         else
    #             echo "Failed to install GeForce NOW. Please try installing manually with:"
    #             echo "flatpak install --system GeForceNOW com.nvidia.geforcenow"
    #         fi
    #     fi
    #     # Only proceed with Steam integration if installation was successful
    #     if [ "$installed" = true ]; then
    #         # Create launcher script for Steam
    #         local script_path="$HOME/Applications/streaming_scripts/geforce-now.sh"
    #         echo "#!/bin/bash" > "$script_path"
    #         echo "flatpak run com.nvidia.geforcenow" >> "$script_path"
    #         chmod +x "$script_path"
    #         # Add to Steam
    #         steamos-add-to-steam "$script_path"
    #         echo "Added GeForce NOW to Steam successfully!"
    #     else
    #         echo "Skipping Steam integration due to installation failure."
    #     fi
    # }
    # Process user choice
    case "$CHOICE" in
        "YouTube") install_vacuumtube ;;
        "Netflix") create_script "netflix" "netflix" ;;
        "Amazon Luna") create_script "amazon-luna" "amazonLuna" ;;
        "Disney Plus") create_script "disney-plus" "disneyPlus" ;;
        "Amazon Prime Video") create_script "prime-video" "amazonPrimeVideo" ;;
        "Apple TV") create_script "apple-tv" "appleTv" ;;
        "Curiosity Stream") create_script "curiosity-stream" "curiosityStream" ;;
        "Crunchyroll") install_crunchyroll ;;
        "GeForce Now") create_script "geforce-now" "geForceNow" ;;
        "HBO Max") create_script "hbo-max" "hboMax" ;;
        "Hulu") create_script "hulu" "hulu" ;;
        "Plex HTPC") install_plex_htpc ;;
        "Jellyfin Media Player") install_jellyfin_media_player ;;
        "Paramount Plus") create_script "paramount-plus" "paramountPlus" ;;
        "Peacock") create_script "peacock" "peacock" ;;
        "Sling TV") create_script "sling-tv" "slingTV" ;;
        "Spotify") create_script "spotify" "spotify" ;;
        "Vimeo") create_script "vimeo" "vimeo" ;;
        "Xbox Cloud Gaming") create_script "xbox-cloud" "xboxGamePassStreaming" ;;
        "YouTube Music") create_script "youtube-music" "youtubeMusic" ;;
        "YouTube TV") create_script "youtube-tv" "youTubeTV" ;;
        *) echo "Invalid choice" ; exit 1 ;;
    esac

# Download and install latest Mesa Git build from mesa-maker releases for testing cutting-edge graphics features
[group("system")]
_mesa-git ACTION="":
    #!/usr/bin/bash
    source /usr/lib/ujust/ujust.sh
    OPTION={{ ACTION }}
    MESA_INSTALL_DIR="$HOME/mesa-git"
    MESA_MAKER_REPO="https://api.github.com/repos/xXJSONDeruloXx/mesa-maker/releases/latest"
    TEMP_DIR=$(mktemp -d)

    if [[ $UID -eq 0 ]]; then
        echo -e "\n${red}${bold}This script should not be run as root.${normal}\n"
        exit 1
    fi

    # Show status at the top with spacing and usage info
    echo ""
    echo -e "${bold}${blue}═══════════════════════════════════════════════════════════════${normal}"
    if [ -d "$MESA_INSTALL_DIR" ]; then
        echo -e "${green}${bold}Mesa Git installation found!${normal}"
        echo -e "${blue}Location:${normal}   $MESA_INSTALL_DIR"
        if [ -f "$MESA_INSTALL_DIR/build-info.txt" ]; then
            echo -e "${blue}Version:${normal}    $(cat "$MESA_INSTALL_DIR/build-info.txt" | head -1)"
        fi
        echo ""
        echo -e "${yellow}To use with Steam:${normal}"
        echo -e "  Set your game's launch options to:"
        echo -e "  ${bold}mesa-git %command%${normal}"
        echo ""
        echo -e "${yellow}To use with any program:${normal}"
        echo -e "  ${bold}mesa-git <your-program> [args...]${normal}"
        echo ""
    else
        echo -e "${red}${bold}Mesa Git installation not found${normal}"
        echo "Run 'ujust _mesa-git download' to get the latest release."
        echo ""
    fi
    echo -e "${bold}${blue}═══════════════════════════════════════════════════════════════${normal}"
    echo ""
    echo -e "${bold}Mesa Git Installer${normal}"
    echo -e "${blue}Choose an action:${normal}"
    echo -e "  ${bold}Download Mesa (latest)${normal}    - Download Mesa from the latest mesa-maker release."
    echo -e "  ${bold}Reinstall Mesa (force)${normal}    - Force a clean reinstall, even if already installed."
    echo -e "  ${bold}Cleanup Mesa install${normal}      - Remove Mesa Git installation."
    echo -e "  ${bold}Exit${normal}                      - Exit this menu."
    echo ""
    OPTION=$(ugum choose "Download Mesa (latest)" "Reinstall Mesa (force)" "Cleanup Mesa install" "Exit")
    case "$OPTION" in
        "Download Mesa (latest)") OPTION="download" ;;
        "Reinstall Mesa (force)") OPTION="reinstall" ;;
        "Cleanup Mesa install") OPTION="cleanup" ;;
        "Exit"|*) exit 0 ;;
    esac

    if [ "$OPTION" = "cleanup" ]; then
        echo -e "${yellow}Cleaning up Mesa Git installation...${normal}"
        if [ -d "$MESA_INSTALL_DIR" ]; then
            echo "Removing Mesa installation at $MESA_INSTALL_DIR..."
            rm -rf "$MESA_INSTALL_DIR"
        fi
        echo -e "${green}Mesa Git cleanup completed${normal}"
        exit 0
    fi

    if [ "$OPTION" = "reinstall" ]; then
        echo -e "${yellow}Forcing reinstall of Mesa Git...${normal}"
        rm -rf "$MESA_INSTALL_DIR"
    elif [ "$OPTION" = "download" ]; then
        if [ -d "$MESA_INSTALL_DIR" ]; then
            echo -e "${yellow}${bold}Mesa Git installation already exists at $MESA_INSTALL_DIR${normal}"
            echo "Use the picker to reinstall or clean up."
            exit 0
        fi
    fi

    # Cleanup temp directory on exit
    trap "rm -rf '$TEMP_DIR'" EXIT

    echo -e "${blue}Fetching latest Mesa release information...${normal}"

    # Get download URL for mesa-git.zip from latest release
    DOWNLOAD_URL=$(curl -s "$MESA_MAKER_REPO" | grep -o '"browser_download_url": *"[^"]*mesa-git\.zip"' | grep -o 'https://[^"]*')

    if [ -z "$DOWNLOAD_URL" ]; then
        echo -e "${red}${bold}Error: Could not find mesa-git.zip in latest release${normal}"
        echo "Please check https://github.com/xXJSONDeruloXx/mesa-maker/releases"
        exit 1
    fi

    echo -e "${blue}Downloading Mesa Git from: ${normal}$DOWNLOAD_URL"

    # Download the zip file
    if ! curl -L -o "$TEMP_DIR/mesa-git.zip" "$DOWNLOAD_URL"; then
        echo -e "${red}${bold}Error: Failed to download Mesa Git archive${normal}"
        exit 1
    fi

    echo -e "${blue}Extracting Mesa Git to $MESA_INSTALL_DIR...${normal}"

    # Create the installation directory
    mkdir -p "$MESA_INSTALL_DIR"

    # Extract the zip file
    if ! unzip -q "$TEMP_DIR/mesa-git.zip" -d "$TEMP_DIR"; then
        echo -e "${red}${bold}Error: Failed to extract Mesa Git archive${normal}"
        exit 1
    fi

    # Find the extracted directory (should contain the mesa files)
    EXTRACTED_DIR=$(find "$TEMP_DIR" -name "lib64" -type d | head -1 | xargs dirname)

    if [ -z "$EXTRACTED_DIR" ]; then
        echo -e "${red}${bold}Error: Could not find lib64 directory in extracted archive${normal}"
        exit 1
    fi

    # Move contents to installation directory
    cp -r "$EXTRACTED_DIR"/* "$MESA_INSTALL_DIR/"

    echo -e "\n${bold}${green}Mesa Git installation completed!${normal}\n"
    echo -e "${blue}═══════════════════════════════════════════════════════════════${normal}"
    echo -e "${bold}${blue}Installation Location:${normal} ${bold}$MESA_INSTALL_DIR${normal}"
    if [ -f "$MESA_INSTALL_DIR/build-info.txt" ]; then
        echo -e "${bold}${blue}Version:${normal} ${bold}$(cat "$MESA_INSTALL_DIR/build-info.txt" | head -1)${normal}"
    fi
    echo -e "${yellow}${bold}Usage Examples:${normal}"
    echo -e "  ${bold}# Test OpenGL:${normal}"
    echo -e "  ${green}mesa-git glxinfo | grep 'OpenGL version'${normal}"
    echo -e "  ${bold}# Test Vulkan:${normal}"
    echo -e "  ${green}mesa-git vulkaninfo | head -20${normal}"
    echo -e "  ${bold}# Run application with custom Mesa:${normal}"
    echo -e "  ${green}mesa-git your-application${normal}"
    echo -e "  ${bold}# Steam launch option:${normal}"
    echo -e "  ${green}mesa-git %command%${normal}"
    echo -e "${blue}═══════════════════════════════════════════════════════════════${normal}\n"

# Interactive picker for ujust recipes
[group("utilities")]
pick:
    #!/usr/bin/env bash
    set -euo pipefail

    REPO="ublue-os/bazzite-ujust-picker"
    DEST="$HOME/.local/bin/ujust-picker"

    # Ensure local bin directory exists
    mkdir -p "$(dirname "$DEST")"

    echo "Checking for latest release from GitHub..."
    API_JSON=$(curl -fsSL "https://api.github.com/repos/$REPO/releases/latest" || true)

    if [[ -z "$API_JSON" ]]; then
        if [[ -f "$DEST" ]]; then
            echo "⚠️  GitHub unreachable. Using existing binary at $DEST"
            clear
            exec "$DEST"
        else
            echo "❌ GitHub unreachable and no local binary found. Falling back to list view."
            just --choose
            exit 0
        fi
    fi

    # Parse latest asset and tag
    ASSET_URL=$(echo "$API_JSON" | jq -r '.assets[] | select(.name | test("x86_64$")) | .browser_download_url')
    TAG_NAME=$(echo "$API_JSON" | jq -r '.tag_name')
    CACHED_TAG_FILE="$DEST.version"

    if [[ -z "$ASSET_URL" ]]; then
        echo "❌ Could not locate x86_64 asset in the latest release."
        exit 1
    fi

    # Check if we already have the latest version
    if [[ -f "$DEST" && -f "$CACHED_TAG_FILE" ]]; then
        CURRENT_TAG=$(<"$CACHED_TAG_FILE")
        if [[ "$CURRENT_TAG" == "$TAG_NAME" ]]; then
            echo "✅ Binary already up to date ($TAG_NAME). Running..."
            clear
            exec "$DEST"
        fi
    fi

    echo "⬇️  Downloading updated binary from release $TAG_NAME"
    curl -L "$ASSET_URL" -o "$DEST"
    chmod +x "$DEST"
    echo "$TAG_NAME" > "$CACHED_TAG_FILE"

    echo "🚀 Running picker..."
    clear
    exec "$DEST"

# Install and configure Decky Loader (https://github.com/SteamDeckHomebrew/decky-loader) and plugins for alternative handhelds. Options: status | install | install-prerelease | uninstall
[group("gaming")]
setup-decky ACTION="":
    #!/usr/bin/bash
    if [[ $(id -u) -eq 0 ]]; then
        echo >&2 "ERROR: Do not run this with sudo"
        exit 1
    fi
    source /usr/lib/ujust/ujust.sh
    get_status_token() {
      local decky_service="/etc/systemd/system/plugin_loader.service"
      if [[ ! -f /etc/systemd/system/multi-user.target.wants/plugin_loader.service ]]; then
        echo "uninstall"
      elif [[ -r "$decky_service" ]] && grep -q 'Environment=LOG_LEVEL=DEBUG' "$decky_service"; then
        echo "install-prerelease"
      elif [[ -r "$decky_service" ]]; then
        echo "install"
      else
        return 1
      fi
    }
    DECKY_STATE="${b}${red}Not Installed${n}"
    case "$(get_status_token)" in
      install)
        DECKY_STATE="${b}${green}Installed${n}"
        ;;
      install-prerelease)
        DECKY_STATE="${b}${yellow}Installed (Prerelease)${n}"
        ;;
      uninstall)
        DECKY_STATE="${b}${red}Not Installed${n}"
        ;;
    esac
    install_release() {
      export HOME=$(getent passwd ${SUDO_USER:-$USER} | cut -d: -f6)
      if [ ! -L "/home/deck" ] && [ ! -e "/home/deck" ]  && [ "$HOME" != "/home/deck" ]; then
        echo "Making a /home/deck symlink to fix plugins that do not use environment variables."
        sudo ln -sf "$HOME" /home/deck
      fi
      curl -L https://github.com/SteamDeckHomebrew/decky-installer/releases/latest/download/install_release.sh | sh
      sudo chcon -R -t bin_t $HOME/homebrew/services/PluginLoader
    }
    install_prerelease() {
      export HOME=$(getent passwd ${SUDO_USER:-$USER} | cut -d: -f6)
      if [ ! -L "/home/deck" ] && [ ! -e "/home/deck" ]  && [ "$HOME" != "/home/deck" ]; then
        echo "Making a /home/deck symlink to fix plugins that do not use environment variables."
        sudo ln -sf "$HOME" /home/deck
      fi
      curl -L https://github.com/SteamDeckHomebrew/decky-installer/releases/latest/download/install_prerelease.sh | sh
      sudo chcon -R -t bin_t $HOME/homebrew/services/PluginLoader
    }
    uninstall() {
      echo "Uninstalling Decky Loader..."
      curl -L https://github.com/SteamDeckHomebrew/decky-installer/releases/latest/download/uninstall.sh | sh
      echo "Decky Loader has been uninstalled."
    }
    OPTION={{ ACTION }}
    if [ "$OPTION" == "help" ]; then
      echo "Usage: ujust setup-decky <option>"
      echo "  <option>: Specify the quick option to skip the prompt"
      echo "  Use 'status' to print the current portal token"
      echo "  Use 'install' to select Install Decky"
      echo "  Use 'install-prerelease' to select Install Decky Prerelease"
      echo "  Use 'uninstall' to uninstall Decky Loader"
      exit 0
    elif [ "$OPTION" == "status" ]; then
      get_status_token
      exit $?
    elif [ "$OPTION" == "" ]; then
      echo "${bold}Decky Loader setup and configuration${normal}"
      echo "Decky is $DECKY_STATE"
      OPTION=$(ugum choose "Install Decky" "Install Decky Prerelease" "Uninstall Decky" "Exit")
      case "$OPTION" in
        "Install Decky")
        install_release
        ;;
        "Install Decky Prerelease")
        install_prerelease
        ;;
        "Uninstall Decky")
        uninstall
        ;;
        "Exit")
        echo "No changes were made."
        ;;
        *)
        echo "No changes were made."
        ;;
      esac
    elif [[ "$OPTION" == "install" ]]; then
      install_release
      exit 0
    elif [[ "$OPTION" == "install-prerelease" ]] || [[ "$OPTION" == "prerelease" ]]; then
      install_prerelease
      exit 0
    elif [[ "$OPTION" == "uninstall" ]]; then
      uninstall
      exit 0
    fi

# Manage Decky Bazzite Buddy plugin. Options: status | install | uninstall
get-decky-bazzite-buddy ACTION="":
    #!/usr/bin/bash
    source /usr/lib/ujust/ujust.sh
    REPO_OWNER="ublue-os"
    REPO_NAME="decky-bazzite-buddy"
    PLUGIN_NAME="Bazzite Buddy"
    FILENAME="Bazzite.Buddy.zip"
    PLUGIN_BASE_DIR="$HOME/homebrew/plugins"
    PLUGIN_DIR="$HOME/homebrew/plugins/Bazzite Buddy"
    get_status_token() {
        if [[ -d "$PLUGIN_DIR" ]]; then
            echo "install"
        else
            echo "uninstall"
        fi
    }
    get_current_status() {
        if [[ "$(get_status_token)" == "install" ]]; then
            echo "Installed"
        else
            echo "Not Installed"
        fi
    }
    install_plugin() {
        echo "Installing $PLUGIN_NAME..."
        if [ ! -d "$HOME/homebrew" ]; then
            echo "Error: Decky Loader is not installed. Please run 'ujust setup-decky install' first."
            return 1
        fi
        echo "Fetching latest release information for $PLUGIN_NAME..."
        local release_info
        release_info=$(timeout 30 curl -s "https://api.github.com/repos/$REPO_OWNER/$REPO_NAME/releases/latest" || echo "")
        local download_url=""
        if [ -n "$release_info" ]; then
            download_url=$(echo "$release_info" | jq -r --arg filename "$FILENAME" '.assets[] | select(.name == $filename) | .browser_download_url' 2>/dev/null || echo "")
        fi
        local plugin_url
        if [ -z "$download_url" ]; then
            echo "Specified file '$FILENAME' not found in latest release or API timeout. Using direct URL..."
            plugin_url="https://github.com/$REPO_OWNER/$REPO_NAME/releases/latest/download/$FILENAME"
        else
            plugin_url="$download_url"
            echo "Found specified file in release: $plugin_url"
        fi
        if [ ! -d "$PLUGIN_BASE_DIR" ]; then
            echo "Creating plugins directory..."
            sudo mkdir -p "$PLUGIN_BASE_DIR"
        fi
        local temp_dir
        temp_dir=$(mktemp -d)
        cd "$temp_dir" || { echo "Failed to create temp directory"; return 1; }
        if [ -d "$PLUGIN_DIR" ]; then
            echo "Removing existing $PLUGIN_NAME directory..."
            sudo rm -rf "$PLUGIN_DIR"
        fi
        echo "Downloading $PLUGIN_NAME from $plugin_url..."
        local temp_file="plugin_file"
        if ! timeout 60 curl -L -o "$temp_file" "$plugin_url"; then
            echo "Download failed or timed out!"
            cd - > /dev/null
            rm -rf "$temp_dir"
            return 1
        fi
        echo "Extracting $PLUGIN_NAME..."
        if [[ "$plugin_url" == *.tar.gz ]]; then
            if ! tar -xzf "$temp_file"; then
                echo "Extraction failed!"
                cd - > /dev/null
                rm -rf "$temp_dir"
                return 1
            fi
        elif [[ "$plugin_url" == *.zip ]]; then
            if ! unzip -o "$temp_file" -d .; then
                echo "Extraction failed!"
                cd - > /dev/null
                rm -rf "$temp_dir"
                return 1
            fi
        else
            echo "Unsupported file type. Only .zip and .tar.gz are supported."
            cd - > /dev/null
            rm -rf "$temp_dir"
            return 1
        fi
        local extracted_folders
        extracted_folders=$(find . -maxdepth 1 -type d -not -name "." | head -n 1)
        if [ -n "$extracted_folders" ] && [ "$extracted_folders" != "./$PLUGIN_NAME" ]; then
            echo "Found plugin folder: $extracted_folders"
            echo "Renaming to $PLUGIN_NAME..."
            mv "$extracted_folders" "./$PLUGIN_NAME"
        fi
        if [ -d "./$PLUGIN_NAME/$PLUGIN_NAME" ]; then
            echo "Fixing nested folder structure..."
            mv "./$PLUGIN_NAME/$PLUGIN_NAME/"* "./$PLUGIN_NAME/" 2>/dev/null || true
            rm -rf "./$PLUGIN_NAME/$PLUGIN_NAME"
        fi
        if [ -d "./$PLUGIN_NAME" ]; then
            echo "Installing $PLUGIN_NAME to $PLUGIN_BASE_DIR..."
            sudo mv "./$PLUGIN_NAME" "$PLUGIN_BASE_DIR/"
            echo "Setting correct permissions..."
            sudo find "$PLUGIN_DIR" -name "*.sh" -exec chmod +x {} \; 2>/dev/null || true
            sudo find "$PLUGIN_DIR" -name "*.py" -exec chmod +x {} \; 2>/dev/null || true
            echo "$PLUGIN_NAME has been installed successfully!"
            echo "Please restart Decky Loader to activate the plugin."
        else
            echo "Installation failed. Plugin folder could not be found."
            cd - > /dev/null
            rm -rf "$temp_dir"
            return 1
        fi
        cd - > /dev/null
        rm -rf "$temp_dir"
        return 0
    }
    uninstall_plugin() {
        if [[ -d "$PLUGIN_DIR" ]]; then
            sudo rm -rf "$PLUGIN_DIR"
            echo "Bazzite Buddy has been uninstalled."
        else
            echo "Bazzite Buddy is not installed."
        fi
    }
    OPTION="{{ ACTION }}"
    if [[ "$OPTION" == "status" ]]; then
        get_status_token
        exit 0
    elif [[ "$OPTION" == "install" ]]; then
        install_plugin
        exit 0
    elif [[ "$OPTION" == "uninstall" ]]; then
        uninstall_plugin
        exit 0
    elif [[ -z "$OPTION" ]]; then
        current_status=$(get_current_status)
        echo "${bold}Decky Bazzite Buddy plugin${normal}"
        echo "Current status: $current_status"
        OPTION=$(ugum choose "Install" "Uninstall" "Exit without changes")
        case "$OPTION" in
            "Install")
                install_plugin
                ;;
            "Uninstall")
                uninstall_plugin
                ;;
            *)
                echo "No changes made."
                ;;
        esac
        exit 0
    fi

# Manage Decky Lossless Scaling plugin. Options: status | install | uninstall
get-decky-lossless-scaling ACTION="":
    #!/usr/bin/bash
    source /usr/lib/ujust/ujust.sh
    REPO_OWNER="xXJSONDeruloXx"
    REPO_NAME="decky-lsfg-vk"
    PLUGIN_NAME="decky-lsfg-vk"
    FILENAME="Decky.LSFG-VK.zip"
    PLUGIN_BASE_DIR="$HOME/homebrew/plugins"
    PLUGIN_DIR="$HOME/homebrew/plugins/decky-lsfg-vk"
    get_status_token() {
        if [[ -d "$PLUGIN_DIR" ]]; then
            echo "install"
        else
            echo "uninstall"
        fi
    }
    get_current_status() {
        if [[ "$(get_status_token)" == "install" ]]; then
            echo "Installed"
        else
            echo "Not Installed"
        fi
    }
    install_plugin() {
        echo "Installing $PLUGIN_NAME..."
        if [ ! -d "$HOME/homebrew" ]; then
            echo "Error: Decky Loader is not installed. Please run 'ujust setup-decky install' first."
            return 1
        fi
        echo "Fetching latest release information for $PLUGIN_NAME..."
        local release_info
        release_info=$(timeout 30 curl -s "https://api.github.com/repos/$REPO_OWNER/$REPO_NAME/releases/latest" || echo "")
        local download_url=""
        if [ -n "$release_info" ]; then
            download_url=$(echo "$release_info" | jq -r --arg filename "$FILENAME" '.assets[] | select(.name == $filename) | .browser_download_url' 2>/dev/null || echo "")
        fi
        local plugin_url
        if [ -z "$download_url" ]; then
            echo "Specified file '$FILENAME' not found in latest release or API timeout. Using direct URL..."
            plugin_url="https://github.com/$REPO_OWNER/$REPO_NAME/releases/latest/download/$FILENAME"
        else
            plugin_url="$download_url"
            echo "Found specified file in release: $plugin_url"
        fi
        if [ ! -d "$PLUGIN_BASE_DIR" ]; then
            echo "Creating plugins directory..."
            sudo mkdir -p "$PLUGIN_BASE_DIR"
        fi
        local temp_dir
        temp_dir=$(mktemp -d)
        cd "$temp_dir" || { echo "Failed to create temp directory"; return 1; }
        if [ -d "$PLUGIN_DIR" ]; then
            echo "Removing existing $PLUGIN_NAME directory..."
            sudo rm -rf "$PLUGIN_DIR"
        fi
        echo "Downloading $PLUGIN_NAME from $plugin_url..."
        local temp_file="plugin_file"
        if ! timeout 60 curl -L -o "$temp_file" "$plugin_url"; then
            echo "Download failed or timed out!"
            cd - > /dev/null
            rm -rf "$temp_dir"
            return 1
        fi
        echo "Extracting $PLUGIN_NAME..."
        if [[ "$plugin_url" == *.tar.gz ]]; then
            if ! tar -xzf "$temp_file"; then
                echo "Extraction failed!"
                cd - > /dev/null
                rm -rf "$temp_dir"
                return 1
            fi
        elif [[ "$plugin_url" == *.zip ]]; then
            if ! unzip -o "$temp_file" -d .; then
                echo "Extraction failed!"
                cd - > /dev/null
                rm -rf "$temp_dir"
                return 1
            fi
        else
            echo "Unsupported file type. Only .zip and .tar.gz are supported."
            cd - > /dev/null
            rm -rf "$temp_dir"
            return 1
        fi
        local extracted_folders
        extracted_folders=$(find . -maxdepth 1 -type d -not -name "." | head -n 1)
        if [ -n "$extracted_folders" ] && [ "$extracted_folders" != "./$PLUGIN_NAME" ]; then
            echo "Found plugin folder: $extracted_folders"
            echo "Renaming to $PLUGIN_NAME..."
            mv "$extracted_folders" "./$PLUGIN_NAME"
        fi
        if [ -d "./$PLUGIN_NAME/$PLUGIN_NAME" ]; then
            echo "Fixing nested folder structure..."
            mv "./$PLUGIN_NAME/$PLUGIN_NAME/"* "./$PLUGIN_NAME/" 2>/dev/null || true
            rm -rf "./$PLUGIN_NAME/$PLUGIN_NAME"
        fi
        if [ -d "./$PLUGIN_NAME" ]; then
            echo "Installing $PLUGIN_NAME to $PLUGIN_BASE_DIR..."
            sudo mv "./$PLUGIN_NAME" "$PLUGIN_BASE_DIR/"
            echo "Setting correct permissions..."
            sudo find "$PLUGIN_DIR" -name "*.sh" -exec chmod +x {} \; 2>/dev/null || true
            sudo find "$PLUGIN_DIR" -name "*.py" -exec chmod +x {} \; 2>/dev/null || true
            echo "$PLUGIN_NAME has been installed successfully!"
            echo "Please restart Decky Loader to activate the plugin."
        else
            echo "Installation failed. Plugin folder could not be found."
            cd - > /dev/null
            rm -rf "$temp_dir"
            return 1
        fi
        cd - > /dev/null
        rm -rf "$temp_dir"
        return 0
    }
    uninstall_plugin() {
        if [[ -d "$PLUGIN_DIR" ]]; then
            sudo rm -rf "$PLUGIN_DIR"
            echo "Decky Lossless Scaling has been uninstalled."
        else
            echo "Decky Lossless Scaling is not installed."
        fi
    }
    OPTION="{{ ACTION }}"
    if [[ "$OPTION" == "status" ]]; then
        get_status_token
        exit 0
    elif [[ "$OPTION" == "install" ]]; then
        install_plugin
        exit 0
    elif [[ "$OPTION" == "uninstall" ]]; then
        uninstall_plugin
        exit 0
    elif [[ -z "$OPTION" ]]; then
        current_status=$(get_current_status)
        echo "${bold}Decky Lossless Scaling plugin${normal}"
        echo "Current status: $current_status"
        OPTION=$(ugum choose "Install" "Uninstall" "Exit without changes")
        case "$OPTION" in
            "Install")
                install_plugin
                ;;
            "Uninstall")
                uninstall_plugin
                ;;
            *)
                echo "No changes made."
                ;;
        esac
        exit 0
    fi

# Manage Decky Framegen plugin. Options: status | install | uninstall
get-framegen ACTION="":
    #!/usr/bin/bash
    source /usr/lib/ujust/ujust.sh
    REPO_OWNER="xXJSONDeruloXx"
    REPO_NAME="Decky-Framegen"
    PLUGIN_NAME="Decky-Framegen"
    FILENAME="Decky-Framegen.zip"
    PLUGIN_BASE_DIR="$HOME/homebrew/plugins"
    PLUGIN_DIR="$HOME/homebrew/plugins/Decky-Framegen"
    get_status_token() {
        if [[ -d "$PLUGIN_DIR" ]]; then
            echo "install"
        else
            echo "uninstall"
        fi
    }
    get_current_status() {
        if [[ "$(get_status_token)" == "install" ]]; then
            echo "Installed"
        else
            echo "Not Installed"
        fi
    }
    install_plugin() {
        echo "Installing $PLUGIN_NAME..."
        if [ ! -d "$HOME/homebrew" ]; then
            echo "Error: Decky Loader is not installed. Please run 'ujust setup-decky install' first."
            return 1
        fi
        echo "Fetching latest release information for $PLUGIN_NAME..."
        local release_info
        release_info=$(timeout 30 curl -s "https://api.github.com/repos/$REPO_OWNER/$REPO_NAME/releases/latest" || echo "")
        local download_url=""
        if [ -n "$release_info" ]; then
            download_url=$(echo "$release_info" | jq -r --arg filename "$FILENAME" '.assets[] | select(.name == $filename) | .browser_download_url' 2>/dev/null || echo "")
        fi
        local plugin_url
        if [ -z "$download_url" ]; then
            echo "Specified file '$FILENAME' not found in latest release or API timeout. Using direct URL..."
            plugin_url="https://github.com/$REPO_OWNER/$REPO_NAME/releases/latest/download/$FILENAME"
        else
            plugin_url="$download_url"
            echo "Found specified file in release: $plugin_url"
        fi
        if [ ! -d "$PLUGIN_BASE_DIR" ]; then
            echo "Creating plugins directory..."
            sudo mkdir -p "$PLUGIN_BASE_DIR"
        fi
        local temp_dir
        temp_dir=$(mktemp -d)
        cd "$temp_dir" || { echo "Failed to create temp directory"; return 1; }
        if [ -d "$PLUGIN_DIR" ]; then
            echo "Removing existing $PLUGIN_NAME directory..."
            sudo rm -rf "$PLUGIN_DIR"
        fi
       echo "Downloading $PLUGIN_NAME from $plugin_url..."
       local temp_file="$FILENAME"

       if ! timeout 120 curl -L -o "$temp_file" "$plugin_url"; then
           echo "Download failed or timed out!"
           cd - > /dev/null
           rm -rf "$temp_dir"
           return 1
       fi
        echo "Extracting $PLUGIN_NAME..."
        if [[ "$plugin_url" == *.tar.gz ]]; then
            if ! tar -xzf "$temp_file"; then
                echo "Extraction failed!"
                cd - > /dev/null
                rm -rf "$temp_dir"
                return 1
            fi
        elif [[ "$plugin_url" == *.zip ]]; then
            if ! unzip -o "$temp_file" -d .; then
                echo "Extraction failed!"
                cd - > /dev/null
                rm -rf "$temp_dir"
                return 1
            fi
        else
            echo "Unsupported file type. Only .zip and .tar.gz are supported."
            cd - > /dev/null
            rm -rf "$temp_dir"
            return 1
        fi
        local extracted_folders
        extracted_folders=$(find . -maxdepth 1 -type d -not -name "." | head -n 1)
        if [ -n "$extracted_folders" ] && [ "$extracted_folders" != "./$PLUGIN_NAME" ]; then
            echo "Found plugin folder: $extracted_folders"
            echo "Renaming to $PLUGIN_NAME..."
            mv "$extracted_folders" "./$PLUGIN_NAME"
        fi
        if [ -d "./$PLUGIN_NAME/$PLUGIN_NAME" ]; then
            echo "Fixing nested folder structure..."
            mv "./$PLUGIN_NAME/$PLUGIN_NAME/"* "./$PLUGIN_NAME/" 2>/dev/null || true
            rm -rf "./$PLUGIN_NAME/$PLUGIN_NAME"
        fi
        if [ -d "./$PLUGIN_NAME" ]; then
            echo "Installing $PLUGIN_NAME to $PLUGIN_BASE_DIR..."
            sudo mv "./$PLUGIN_NAME" "$PLUGIN_BASE_DIR/"
            echo "Setting correct permissions..."
            sudo find "$PLUGIN_DIR" -name "*.sh" -exec chmod +x {} \; 2>/dev/null || true
            sudo find "$PLUGIN_DIR" -name "*.py" -exec chmod +x {} \; 2>/dev/null || true
            echo "$PLUGIN_NAME has been installed successfully!"
            echo "Please restart Decky Loader to activate the plugin."
        else
            echo "Installation failed. Plugin folder could not be found."
            cd - > /dev/null
            rm -rf "$temp_dir"
            return 1
        fi
        cd - > /dev/null
        rm -rf "$temp_dir"
        return 0
    }
    uninstall_plugin() {
        if [[ -d "$PLUGIN_DIR" ]]; then
            sudo rm -rf "$PLUGIN_DIR"
            echo "Decky Framegen has been uninstalled."
        else
            echo "Decky Framegen is not installed."
        fi
    }
    OPTION="{{ ACTION }}"
    if [[ "$OPTION" == "status" ]]; then
        get_status_token
        exit 0
    elif [[ "$OPTION" == "install" ]]; then
        install_plugin
        exit 0
    elif [[ "$OPTION" == "uninstall" ]]; then
        uninstall_plugin
        exit 0
    elif [[ -z "$OPTION" ]]; then
        current_status=$(get_current_status)
        echo "${bold}Decky Framegen plugin${normal}"
        echo "Current status: $current_status"
        OPTION=$(ugum choose "Install" "Uninstall" "Exit without changes")
        case "$OPTION" in
            "Install")
                install_plugin
                ;;
            "Uninstall")
                uninstall_plugin
                ;;
            *)
                echo "No changes made."
                ;;
        esac
        exit 0
    fi

# Detects if you are on an unverified official image and rebases you to the signed version.
verify-image:
    #!/usr/bin/bash
    set -euo pipefail

    echo "Checking image verification status..."

    # Define variables
    REF=$(rpm-ostree status --json | jq -r '.deployments[0]["container-image-reference"]' || echo "")
    # FIXED: Added the trailing colon below so it gets removed during replacement
    BAD="ostree-unverified-registry:"
    GOOD="ostree-image-signed:docker://"

    # Logic: Check for Unverified AND Official
    if [[ "$REF" == *"$BAD"* ]] && [[ "$REF" == *"ghcr.io/ublue-os/"* ]]; then
        echo "⚠️  UNVERIFIED OFFICIAL IMAGE DETECTED"
        echo "Current: $REF"

        # String replacement: Remove BAD from REF
        CLEAN_REF=${REF#*$BAD}

        # Build the new target
        TARGET="$GOOD$CLEAN_REF"

        echo ""
        echo "Target:  $TARGET"
        echo ""
        echo "This will rebase your system to the signed image."
        echo "This allows you to receive secure updates."
        echo ""

        # Prompt user
        read -p "Proceed with rebase? [y/N] " -n 1 -r
        echo ""

        if [[ $REPLY =~ ^[Yy]$ ]]; then
            echo "Requesting root permission to rebase..."
            pkexec rpm-ostree rebase "$TARGET"
        else
            echo "Cancelled."
        fi
    else
        echo "✅ System is either already verified or a custom user image. No action needed."
    fi

add-updater-to-steam:
    #!/usr/bin/bash
    /usr/bin/steamos-add-to-steam /usr/bin/bazzite-updater

# Install ProtonPlus from Flathub
get-protonplus:
    #!/usr/bin/bash
    flatpak install -y flathub com.vysp3r.ProtonPlus

# Add ProtonPlus to Steam Big Picture as a Non-Steam application
add-protonplus-to-steam:
    #!/usr/bin/bash
    /usr/bin/steamos-add-to-steam /var/lib/flatpak/exports/share/applications/com.vysp3r.ProtonPlus.desktop

# Install Punktfunk streaming host
[group("applications")]
install-punktfunk ACTION="":
    #!/usr/bin/bash
    set -euo pipefail

    if [[ "{{ ACTION }}" == "status" ]]; then
        if [[ -f /var/lib/extensions/punktfunk.raw ]]; then
            echo "installed"
        else
            echo "not-installed"
        fi
        exit 0
    fi

    curl -fsSL https://punktfunk.unom.io/install.sh | sh

# Uninstall Punktfunk streaming host
[group("applications")]
uninstall-punktfunk:
    #!/usr/bin/bash
    set -euo pipefail
    curl -fsSL https://punktfunk.unom.io/install.sh | sh -s -- --uninstall

# Configure automatic HDR switching for HTPCs in Steam Gaming Mode
configure-htpc-auto-hdr action="":
    #!/usr/bin/env bash
    set -euo pipefail

    CONFIG_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/environment.d"
    CONFIG_FILE="$CONFIG_DIR/90-gamescope-hdr.conf"
    choice="{{ action }}"
    changed=false

    # Return current state for Bazzite Portal
    if [[ "$choice" == "status" ]]; then
        if [[ -f "$CONFIG_FILE" ]] &&
           grep -qx 'gamescope_hdr_content_driven=true' "$CONFIG_FILE"; then
            echo "enable"
        else
            echo "disable"
        fi
        exit 0
    fi

    if [[ -z "$choice" ]]; then
        echo ""
        echo "=========================================="
        echo "   Bazzite HTPC Automatic HDR Switching"
        echo "=========================================="
        echo ""
        echo "This feature enables automatic HDR switching in Steam"
        echo "Gaming Mode on HTPCs. HDR activates when supported"
        echo "content requests it and returns to SDR otherwise."
        echo ""
        echo "IMPORTANT:"
        echo " - May not work on all hardware or display types."
        echo " - Tested on systems with AMD discrete GPUs."
        echo " - Not intended for handhelds or laptops unless"
        echo "   using an external display."
        echo " - Not meant for internal handheld/laptop screens."
        echo " - May cause unexpected regressions on internal handheld/laptop screens."
        echo " - Steam's QAM HDR toggle may remain visible but"
        echo "   may not function as expected while enabled."
        echo " - Some displays may briefly blank during HDR"
        echo "   transitions."
        echo ""

        if [[ -f "$CONFIG_FILE" ]] &&
           grep -qx 'gamescope_hdr_content_driven=true' "$CONFIG_FILE"; then
            echo "Current status: ENABLED"
        else
            echo "Current status: DISABLED"
        fi

        echo ""
        echo "1) Enable Automatic HDR"
        echo "2) Disable Automatic HDR"
        echo "3) Cancel"
        echo ""

        read -r -p "Select an option [1-3]: " choice || exit 0
    fi

    case "$choice" in
        1|enable)
            if [[ -f "$CONFIG_FILE" ]] &&
               grep -qx 'gamescope_hdr_content_driven=true' "$CONFIG_FILE"; then
                echo ""
                echo "Automatic HDR switching is already enabled."
            else
                mkdir -p "$CONFIG_DIR"
                printf '%s\n' 'gamescope_hdr_content_driven=true' > "$CONFIG_FILE"
                echo ""
                echo "Automatic HDR switching has been ENABLED."
                changed=true
            fi
            ;;
        2|disable)
            if [[ -f "$CONFIG_FILE" ]]; then
                rm "$CONFIG_FILE"
                echo ""
                echo "Automatic HDR switching has been DISABLED."
                changed=true
            else
                echo ""
                echo "Automatic HDR switching is already disabled."
            fi
            ;;
        3|cancel)
            echo "No changes made."
            exit 0
            ;;
        *)
            echo "Invalid selection: $choice"
            echo "Valid options: enable, disable, status"
            exit 1
            ;;
    esac

    if [[ "$changed" == true ]]; then
        echo ""
        echo "IMPORTANT: Restart your PC"
        echo "for this change to take effect."
        echo "Restarting Steam alone is not sufficient."
    fi
    echo ""

# Set up global FSR 4 upscaling for compatible Proton games.
[group("gaming")]
global-fsr4 ACTION="" VALUE="":
    #!/usr/bin/bash
    set -- {{ quote(ACTION) }} {{ quote(VALUE) }}
    # Manage a user-supplied AMD FSR provider and global Proton upscaling options.
    set -euo pipefail

    # --- Config values ---

    DRIVER_VERSION='26.10.1'
    FSR_VERSION='4.1.2'
    DRIVER_URL='https://www.amd.com/en/resources/support-articles/release-notes/rn-rad-win-26-10-1.html'
    DLL_NAME='amdxcffx64.dll'
    DLL_MD5='d044b9133f11a5e4c6d286455215c419'

    DATA_HOME="${XDG_DATA_HOME:-$HOME/.local/share}"
    [[ "$DATA_HOME" == /* ]] || DATA_HOME="$HOME/.local/share"

    FSR_DIR="$DATA_HOME/amd/fsr/$FSR_VERSION"
    DLL="$FSR_DIR/$DLL_NAME"

    # Retain the locations used by the existing Bazzite recipes.
    ENV_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/environment.d"
    ENV_FILE="$ENV_DIR/99-proton-fsr4.conf"
    LEGACY_FILES=("$ENV_DIR/99-proton-fsr4-rdna3.conf" "$ENV_DIR/proton-fsr4.conf")

    DOWNLOAD_DIR="$HOME/Downloads"
    if command -v xdg-user-dir >/dev/null; then
        DOWNLOAD_DIR="$(xdg-user-dir DOWNLOAD)" || DOWNLOAD_DIR="$HOME/Downloads"
    fi
    [[ -n "$DOWNLOAD_DIR" && "$DOWNLOAD_DIR" == /* ]] || DOWNLOAD_DIR="$HOME/Downloads"


    # --- Small helpers ---

    error() {
        printf 'Error: %s\n' "$*" >&2
    }

    verified() {
        [[ -f "$DLL" ]] &&
            [[ "$(md5sum -- "$DLL" | cut -d ' ' -f 1)" == "$DLL_MD5" ]]
    }

    confirm() {
        local answer

        if command -v ugum >/dev/null; then
            ugum confirm "$1"
        else
            read -r -p "$1 [y/N] " answer || return 1
            [[ "${answer,,}" == y || "${answer,,}" == yes ]]
        fi
    }

    choose() {
        local selected

        if command -v ugum >/dev/null; then
            ugum choose "$@"
        else
            PS3='Enter the number of your choice: '
            select selected in "$@"; do
                [[ -n "$selected" ]] && {
                    printf '%s\n' "$selected"
                    return 0
                }
            done
            return 1
        fi
    }

    restart_notice() {
        printf '%s\n' 'To apply your new global settings, log out and back in or restart your device.' \
            'Make sure your game launchers, including Steam, are fully closed and reopened before testing a game.'
    }

    # --- Reading and writing the environment.d settings files ---

    # Read values without sourcing arbitrary configuration as shell code.
    read_setting() {
        local key="$1" file="$2" value

        [[ -f "$file" ]] || return 0

        value=$(awk -v key="$key" '$0 ~ "^[[:space:]]*" key "[[:space:]]*=" {sub(/^[^=]*=[[:space:]]*/, ""); v=$0} END {print v}' "$file")
        if [[ "$value" == \"*\" ]]; then value="${value:1:${#value}-2}"; fi
        printf '%s' "$value"
    }

    get_upgrade() {
        local value file

        # Preserve the old RDNA3 flag rather than silently converting it to 1.
        for file in "$ENV_FILE" "${LEGACY_FILES[@]}"; do
            value=$(read_setting PROTON_FSR4_UPGRADE "$file")
            if [[ -n "$value" ]]; then
                printf '%s' "$value"
                return
            fi
        done

        for file in "$ENV_FILE" "${LEGACY_FILES[@]}"; do
            if [[ $(read_setting PROTON_FSR4_RDNA3_UPGRADE "$file") == 1 ]]; then
                printf 'legacy-rdna3'
                return
            fi
        done
    }

    get_model() {
        local model file

        for file in "$ENV_FILE" "${LEGACY_FILES[@]}"; do
            model=$(read_setting PROTON_FSR4_MODEL "$file")
            [[ -n "$model" ]] || model=$(read_setting FSR4_MODEL "$file")
            if [[ -n "$model" ]]; then
                model="${model,,}"
                if valid_model "$model"; then
                    printf '%s' "$model"
                    return
                fi
            fi
        done

        printf 'auto'
    }

    valid_model() {
        case "$1" in
            auto | fp8 | int8 | int8_lite | int8_rdna2) return 0 ;;
            *) return 1 ;;
        esac
    }

    # Only edit the FSR settings managed by these recipes. Preserve unrelated lines.
    # Use atomic replacement and never source these files as shell scripts.
    rewrite_file() {
        local file="$1" upgrade="$2" model="$3" temp

        mkdir -p -- "$ENV_DIR"
        temp=$(mktemp "$ENV_DIR/.fsr4.XXXXXXXX")

        if [[ -f "$file" ]]; then
            if ! awk '!/^[[:space:]]*(PROTON_FSR4_UPGRADE|PROTON_FSR4_RDNA3_UPGRADE|PROTON_FSR4_MODEL|FSR4_MODEL)[[:space:]]*=/' "$file" > "$temp"; then
                rm -f -- "$temp"
                return 1
            fi
        fi

        if [[ "$upgrade" == legacy-rdna3 ]]; then
            printf 'PROTON_FSR4_RDNA3_UPGRADE=1\n' >> "$temp"
        elif [[ -n "$upgrade" ]]; then
            printf 'PROTON_FSR4_UPGRADE="%s"\n' "$upgrade" >> "$temp"
        fi

        if [[ "$model" != auto ]]; then
            printf 'PROTON_FSR4_MODEL=%s\n' "$model" >> "$temp"
        fi

        if [[ -s "$temp" ]]; then
            mv -fT -- "$temp" "$file"
        else
            rm -f -- "$temp" "$file"
        fi
    }

    write_settings() {
        local upgrade="$1" model="$2" legacy

        valid_model "$model" || {
            error "Unknown model: $model. Choose auto, fp8, int8, int8_lite or int8_rdna2."
            return 1
        }

        # environment.d expands dollar expressions; reject uncommon paths requiring
        # escaping rather than writing a different path than the one verified.
        if [[ "$upgrade" == *'$'* ||
              "$upgrade" == *'"'* ||
              "$upgrade" == *'\'* ||
              "$upgrade" == *$'\n'* ||
              "$upgrade" == *$'\r'* ]]; then
            error 'The provider path contains characters that cannot be used in the global configuration. Your settings have not been changed.'
            return 1
        fi

        rewrite_file "$ENV_FILE" "$upgrade" "$model" || return 1

        for legacy in "${LEGACY_FILES[@]}"; do
            if [[ -f "$legacy" ]]; then
                rewrite_file "$legacy" '' auto || return 1
            fi
        done
    }

    # --- Provider installation ---

    extract_provider() (
        set -euo pipefail
        local archive="${1:-}" tool candidate temp found='' selection
        local -a archives=()

        if verified; then
            printf 'FSR %s is already installed and verified. You do not need to download the driver again.\nProvider location: %s\nYour Downloads folder: %s\n' "$FSR_VERSION" "$DLL" "$DOWNLOAD_DIR"
            return 0
        fi

        for tool in 7zz 7z 7za; do
            if command -v "$tool" >/dev/null; then break; fi
        done
        command -v "$tool" >/dev/null || {
            error 'A 7-Zip compatible extraction tool (7zz, 7z or 7za) is required but was not found. No provider was installed.'
            return 1
        }

        printf '\nTo install this version of FSR 4, you will need the full AMD Software: Adrenalin Edition %s Windows driver package.\n1. Open the following AMD download page in your browser:\n   %s\n' "$DRIVER_VERSION" "$DRIVER_URL"
        printf '2. Download the full Windows driver installer (.exe) and save it to:\n   %s\n3. Wait until the download finishes, then return here to continue.\nYou do not need to install the Windows driver or run the .exe. Bazzite will extract only the required FSR provider.\n\n' "$DOWNLOAD_DIR"

        if [[ -z "$archive" ]]; then
            while :; do
                archives=()
                if [[ -d "$DOWNLOAD_DIR" ]]; then
                    mapfile -d '' -t archives < <(find "$DOWNLOAD_DIR" -maxdepth 1 -type f -iname "*${DRIVER_VERSION}*.exe" -print0)
                fi

                if (( ${#archives[@]} == 1 )); then
                    archive="${archives[0]}"
                    break
                elif (( ${#archives[@]} > 1 )); then
                    selection=$(choose "${archives[@]}" 'Cancel') || return 1
                    [[ "$selection" != Cancel ]] || return 1
                    archive="$selection"
                    break
                fi

                printf 'The required driver installer was not found in your Downloads folder. If you are still downloading it, wait for the download to finish before continuing.\n'
                confirm 'Ready to check Downloads again? Choose No to cancel.' || return 1
            done
        fi

        [[ -f "$archive" ]] || {
            error "Could not find the driver installer at: $archive. Check the file location and try again."
            return 1
        }
        archive=$(realpath -- "$archive") || return 1

        mkdir -p -- "$FSR_DIR" || return 1
        temp=$(mktemp -d "$FSR_DIR/.extract.XXXXXXXX") || return 1
        trap 'rm -rf -- "$temp"' EXIT

        printf 'Extracting the FSR provider from:\n%s\nThis does not install the Windows driver.\n' "$archive"

        # Search the archive recursively, preserve member paths (there may be more
        # than one matching DLL), and accept only the known tested provider hash.
        if ! "$tool" x -y -o"$temp" '-ir!amdxcffx64.dll' "$archive" >/dev/null; then
            error 'Could not extract the FSR provider. Make sure the download is complete and that you downloaded the full AMD Windows driver installer from the link above.'
            return 1
        fi

        while IFS= read -r -d '' candidate; do
            if [[ "$(md5sum -- "$candidate" | cut -d ' ' -f 1)" == "$DLL_MD5" ]]; then
                found="$candidate"
                break
            fi
        done < <(find "$temp" -type f -iname "$DLL_NAME" -print0)

        [[ -n "$found" ]] || {
            error 'The expected FSR provider could not be verified. Check that you downloaded the specified AMD driver version and try again. Any previously installed provider has been left unchanged.'
            return 1
        }

        install -m 0644 -- "$found" "$temp/verified.dll" || return 1
        mv -fT -- "$temp/verified.dll" "$DLL" || return 1

        printf 'FSR %s provider installed and verified successfully.\nProvider location: %s\n' "$FSR_VERSION" "$DLL"
        printf 'The downloaded driver installer is no longer needed for this setup. You can keep it or delete it from:\n%s\n' "$archive"
    )

    # --- Model selection and provider configuration ---

    pick_model() {
        local choice

        printf '%s\n' '' 'Choose an FSR 4 upscaling model for your hardware.' 'These are starting recommendations, not restrictions. You can change the model later.' 'Your Proton version must support the selected model.' >&2

        choice=$(choose 'Automatic - let Proton choose (no global model override)' \
            'FP8 - recommended for RDNA 4 graphics (Radeon RX 9000 series)' \
            'INT8 - Recommended for RDNA 3 GPUs (Radeon RX 7000 series) and high-performance Ryzen AI Max APUs' \
            'INT8 Lite - recommended for handhelds and lower-power APUs (Steam Deck, Z1 Extreme, Z2 Extreme)' \
            'INT8 RDNA2 - recommended for RDNA 2 discrete GPUs (Radeon RX 6000 series)' 'Cancel') || return 1

        case "$choice" in
            Automatic*) printf 'auto' ;;
            FP8*) printf 'fp8' ;;
            INT8\ Lite*) printf 'int8_lite' ;;
            INT8\ RDNA2*) printf 'int8_rdna2' ;;
            INT8*) printf 'int8' ;;
            *) return 1 ;;
        esac
    }

    set_model() {
        valid_model "$1" || {
            error "Unknown model: $1. Choose auto, fp8, int8, int8_lite or int8_rdna2."
            return 1
        }

        write_settings "$(get_upgrade)" "$1"
        printf 'Your global FSR 4 model preference is now: %s\n' "$1"
        restart_notice
    }

    enable_provider() {
        verified || {
            error 'An installed, verified FSR provider was not found. Choose Install FSR 4.1.2 Provider in the Portal, or run ujust global-fsr4 --extract to get started.'
            return 1
        }

        write_settings "$DLL" "$(get_model)"
        printf 'Your installed FSR provider is now configured for compatible Proton games.\nProvider location: %s\n' "$DLL"
        restart_notice
    }

    enable_manifest() {
        write_settings 1 "$(get_model)"
        printf '%s\n' 'Global FSR 4 is now configured to use the provider supplied by your selected Proton version. Provider availability depends on that version.'
        restart_notice
    }

    enable_legacy_rdna3() {
        write_settings legacy-rdna3 "$(get_model)"
        printf '%s\n' 'The original RDNA 3 FSR upgrade option is now enabled (PROTON_FSR4_RDNA3_UPGRADE=1).'
        restart_notice
    }

    disable() {
        write_settings '' auto
        printf '%s\n' 'Global FSR 4 provider and model overrides have been removed. You can still configure FSR separately for individual games.'
        printf 'If you installed a local provider, it has been kept for future use. To remove it manually, delete this file:\n%s\n' "$DLL"
        restart_notice
    }

    # --- Flatpak launcher permissions ---

    flatpak_permissions() {
        local app
        local -a installed=() apps=(com.heroicgameslauncher.hgl io.github.Faugus.faugus-launcher com.usebottles.bottles)

        command -v flatpak >/dev/null || {
            printf 'Flatpak is not installed. No launcher permissions need to be changed.\n'
            return 0
        }

        for app in "${apps[@]}"; do
            if flatpak info "$app" >/dev/null 2>&1; then
                installed+=("$app")
            fi
        done

        (( ${#installed[@]} )) || {
            printf 'No supported Flatpak game launchers (Heroic, Faugus or Bottles) were found. No permissions have been changed.\n'
            return 0
        }

        printf 'Flatpak game launchers may not be able to read the installed FSR provider without permission. The following supported launchers were found:\n'
        printf '  %s\n' "${installed[@]}"
        printf 'Provider directory: %s\n' "$FSR_DIR"

        if confirm 'Allow these launchers read-only access to the FSR provider directory?'; then
            local failed=0
            for app in "${installed[@]}"; do
                if flatpak override --user --filesystem="$FSR_DIR:ro" "$app"; then
                    printf 'Read-only access configured for: %s\n' "$app"
                else
                    error "Could not grant provider access to $app. You can try again or configure access manually."
                    failed=1
                fi
            done

            printf '%s\n' 'Fully close and reopen these launchers to apply the new permissions.' \
                'If a launcher does not pick up your global FSR settings, you can also set the same environment variables in its per-game settings.'
            return "$failed"
        fi

        printf 'No Flatpak permissions changed. You can configure access later from the FSR 4 menu.\n'
    }

    # --- Status reporting ---

    status() {
        local upgrade model enabled=false installed=false checked=false mode=disabled

        upgrade=$(get_upgrade)
        model=$(get_model)

        [[ ! -f "$DLL" ]] || installed=true
        if verified; then checked=true; fi

        case "$upgrade" in
            '' | 0) ;;
            1)
                enabled=true
                mode=manifest
                ;;
            legacy-rdna3)
                enabled=true
                mode=legacy-rdna3
                ;;
            /*)
                enabled=true
                mode=local
                ;;
            *)
                enabled=true
                mode=version
                ;;
        esac

        if [[ "${1:-}" == --json || "${1:-}" == json ]]; then
            jq -n --arg provider_version "$FSR_VERSION" --arg driver_version "$DRIVER_VERSION" \
                --arg provider_path "$DLL" --arg upgrade "$upgrade" --arg mode "$mode" --arg model "$model" \
                --argjson provider_installed "$installed" --argjson provider_verified "$checked" --argjson global_enabled "$enabled" \
                '{provider_version:$provider_version,driver_version:$driver_version,provider_path:$provider_path,provider_installed:$provider_installed,provider_verified:$provider_verified,global_enabled:$global_enabled,provider_mode:$mode,upgrade_value:$upgrade,model:$model}'
        elif [[ "${1:-}" == portal ]]; then
            case "$mode" in
                local) printf 'enable\n' ;;
                disabled) printf 'disable\n' ;;
                *) printf 'enable-manifest\n' ;;
            esac
        elif [[ "$enabled" == true ]]; then
            printf 'enable\n'
        else
            printf 'disable\n'
        fi
    }

    # --- Guided setup ---

    guided_setup() {
        local action model

        printf '\nGlobal FSR 4 setup (current provider override: %s)\n' "$(status)"
        printf '%s\n' 'Configure FSR 4 upscaling for compatible Proton games. Your games and Proton version must support the feature.' 'Install the local provider to use FSR 4.1.2, or let your Proton version manage the provider.' 'These settings do not enable frame generation. Configure that separately for each game.' ''

        action=$(choose 'Install and enable FSR 4.1.2 (AMD driver download)' 'Let Proton manage FSR 4 on a per game basis' 'Choose or change your upscaling model' 'Allow Flatpak game launchers like Heroic or Faugus to use the override' 'Remove global FSR 4 overrides' 'Cancel') || return 0

        case "$action" in
            'Install and enable FSR 4.1.2 (AMD driver download)')
                extract_provider || return 1

                model=$(pick_model) || {
                    printf 'Model selection cancelled. The installed provider has been kept, and your global settings have not changed.\n'
                    return 0
                }

                write_settings "$DLL" "$model"
                printf 'Global FSR %s is configured. Selected model: %s\n' "$FSR_VERSION" "$model"
                restart_notice
                flatpak_permissions
                ;;

            'Let Proton manage FSR 4 on a per game basis')
                model=$(pick_model) || return 0
                write_settings 1 "$model"
                restart_notice
                ;;

            'Choose or change your upscaling model')
                model=$(pick_model) || return 0
                set_model "$model"
                ;;

            'Allow Flatpak game launchers like Heroic or Faugus to use the override')
                flatpak_permissions
                ;;

            'Remove global FSR 4 overrides')
                disable
                ;;

            *)
                printf 'No changes made.\n'
                ;;
        esac
    }

    # --- Command line interface ---

    usage() {
        cat <<'EOF'
    Usage: ujust global-fsr4 [action] [value]
      (no arguments)         Interactive configuration
      --extract [archive]    Extract and verify a user-downloaded AMD installer
      --enable               Enable verified local provider globally
      --enable-manifest      Use Proton's manifest-selected default provider
      --select-model         Interactive model selection
      --set-model MODEL      auto | fp8 | int8 | int8_lite | int8_rdna2
      --flatpak-permissions  Offer read-only provider access to installed launchers
      --disable              Remove global provider and model settings; retain DLL
      --status [--json]      Read configured state, without modifying it
      status portal          Return Portal option ID for current provider mode
      enable                 Legacy compatibility: enable manifest default
      disable                Legacy compatibility: remove global settings
    EOF
    }

    [[ "$EUID" != 0 ]] || {
        error 'Run this setup as your normal user without sudo. FSR settings apply to your own account.'
        exit 1
    }

    case "${1:-}" in
        '')
            guided_setup
            ;;

        --extract | extract)
            extract_provider "${2:-}"
            ;;

        --enable | enable-local)
            enable_provider
            ;;

        --enable-manifest | enable-manifest | enable)
            enable_manifest
            ;;

        --select-model | select-model)
            if model=$(pick_model); then
                set_model "$model"
            fi
            ;;

        --set-model | set-model)
            [[ -n "${2:-}" ]] || { usage >&2; exit 1; }
            set_model "$2"
            ;;

        --flatpak-permissions | flatpak-permissions)
            flatpak_permissions
            ;;

        --disable | disable)
            disable
            ;;

        --status | status)
            status "${2:-}"
            ;;

        legacy-rdna3)
            case "${2:-}" in
                enable | Enable) enable_legacy_rdna3 ;;
                disable | Disable) disable ;;
                status) status ;;
                '') guided_setup ;;
                *) usage >&2; exit 1 ;;
            esac
            ;;

        --help | help | -h)
            usage
            ;;

        *)
            error "Unknown action: $1. Use --help to see available commands."
            usage >&2
            exit 1
            ;;
    esac

# Preserve the former RDNA3 command without adding another chooser entry.
[private]
global-fsr4-rdna3 ACTION="": (global-fsr4 "legacy-rdna3" ACTION)

alias toggle-ssh := ssh

alias toggle-reisub := reisub

alias toggle-automounting := automounting

alias toggle-steamos-automount := steamos-automount

alias enable-tailscale := tailscale

alias toggle-password-feedback := password-feedback

alias toggle-wol := wol

alias cec-backend := cec-mode

alias toggle-cec-sleep := cec-sleep

alias install-asusctl := asus

alias install-steamcmd := get-steamcmd

alias install-emudeck := get-emudeck

alias install-openrgb := openrgb

alias install-resilio-sync := resilio-sync

alias setup-waydroid := configure-waydroid

[private]
alias toggle-global-fsr4 := global-fsr4
