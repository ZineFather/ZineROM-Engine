#!/usr/bin/env bash
# Central safety gate for optional compatibility/security patches.
set -Eeuo pipefail

validate_security_patch_policy() {
    : "${PATCH_SECURE_FOLDER:=true}"

    local -a risk_flags=(
        PATCH_FLAG_SECURE
        PATCH_PRIVATE_SHARE
        PATCH_SHARED_USER_ID_BYPASS
        LOWER_APK_SIGNATURE_SCHEME
        PATCH_KNOX_GUARD
        PATCH_SELINUX_COMPAT
        DISABLE_SECURITY_FEATURES
    )
    # Secure Folder is an explicitly requested compatibility default, not a
    # general-purpose security bypass toggle. Validate it separately so the
    # default-on feature does not require the global risky-patch acknowledgment.
    local -a compatibility_flags=(PATCH_SECURE_FOLDER)
    local flag value selected=0
    local -a enabled=()

    for flag in "${risk_flags[@]}"; do
        value="${!flag:-false}"
        case "$value" in
            true|false) ;;
            *)
                echo "::error::$flag must be true or false (received: $value)."
                return 2
                ;;
        esac
        if [[ "$value" == true ]]; then
            selected=1
            enabled+=("$flag")
        fi
    done

    for flag in "${compatibility_flags[@]}"; do
        value="${!flag:-false}"
        case "$value" in
            true|false) ;;
            *)
                echo "::error::$flag must be true or false (received: $value)."
                return 2
                ;;
        esac
    done


    case "${ACKNOWLEDGE_SECURITY_RISKS:-false}" in
        true|false) ;;
        *)
            echo "::error::ACKNOWLEDGE_SECURITY_RISKS must be true or false."
            return 2
            ;;
    esac

    if [[ "$selected" -eq 1 && "${ACKNOWLEDGE_SECURITY_RISKS:-false}" != true ]]; then
        echo "::error::Risky patches were selected without ACKNOWLEDGE_SECURITY_RISKS=true."
        echo "::error::Review each workflow input warning, then explicitly acknowledge the risks."
        return 1
    fi

    {
        echo "### Optional security patch policy"
        echo
        if [[ "${PATCH_SECURE_FOLDER:-true}" == true ]]; then
            echo "- Secure Folder compatibility: enabled (DAR Knox root-key availability checks are overridden; other Knox-dependent features may be affected)."
        else
            echo "- Secure Folder compatibility: disabled."
        fi
        echo
        if [[ "$selected" -eq 0 ]]; then
            echo "- Safe defaults: no security-weakening optional patches selected."
        else
            echo "> [!WARNING]"
            echo "> The selected patches can weaken privacy protections, package-signature enforcement, Knox protections, SELinux policy, FRP, or data encryption."
            echo
            echo "Selected options:"
            for flag in "${enabled[@]}"; do
                printf -- '- `%s`\n' "$flag"
            done
            echo
            echo "- Risk acknowledgment: confirmed."
        fi
    } >> "${GITHUB_STEP_SUMMARY:-/dev/null}"

    if [[ "$selected" -eq 1 ]]; then
        echo "::warning::Security-risk patches enabled: ${enabled[*]}"
    else
        echo "Security patch policy: safe defaults selected."
    fi
}
