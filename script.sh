#!/bin/bash

BASE_CONFIG_PATH="/config"
KOMETA_CONFIG="$BASE_CONFIG_PATH/config.yml"

# --- DEFAULT CONFIGURATION ---
COMMAND="${COMMAND:-}"
DRY_RUN="${DRY_RUN:-false}"
DEBUG="${DEBUG:-false}"
BACKUP_RETENTION_COUNT="${BACKUP_RETENTION_COUNT:-3}"

# --- UTILITY FUNCTIONS ---

logger_info()  { echo -e "\e[32m[INFO]\e[0m [$(date "+%Y-%m-%d %H:%M:%S")] $1"; }
logger_warn()  { echo -e "\e[33m[WARN]\e[0m [$(date "+%Y-%m-%d %H:%M:%S")] $1"; }
logger_error() { echo -e "\e[31m[ERROR]\e[0m [$(date "+%Y-%m-%d %H:%M:%S")] $1" >&2; }

logger_debug() { 
    if [[ "${DEBUG,,}" == *"true"* ]]; then 
        echo -e "\e[34m[DEBUG]\e[0m [$(date "+%Y-%m-%d %H:%M:%S")] $1"
    fi
}

sanitize_filename() {
    echo "$1" | sed "s/[éèêëÉÈÊË]/e/g; s/[àâäÀÂÄ]/a/g; s/[îïÎÏ]/i/g; s/[ôöÔÖ]/o/g; s/[ùûüÙÛÜ]/u/g; s/[çÇ]/c/g" | tr -c "a-zA-Z0-9" "_" | sed "s/_$//" | sed "s/_\+/_/g" | tr "[:upper:]" "[:lower:]"
}

format_yq_val() {
    local val="$1"
    if [[ "${val,,}" == "true" || "${val,,}" == "false" || "$val" =~ ^[0-9]+$ ]]; then
        echo "${val,,}"
    else
        echo "\"$val\""
    fi
}

# --- INITIALIZATION & PARAMETERS ---

load_env() {
    if [ -f ".env" ]; then
        set -a; source .env; set +a
    fi
}

parse_args() {
    while [[ "$#" -gt 0 ]]; do
        case $1 in
            generate|apply) COMMAND="$1"; shift ;;
            --dry-run) DRY_RUN=true; shift ;;
            --debug) DEBUG=true; shift ;;
            --retention) BACKUP_RETENTION_COUNT="$2"; shift 2 ;;
            *) logger_error "Unknown parameter: $1"; exit 1 ;;
        esac
    done
}

# --- GENERATE MODE (Light-Touch Patching) ---

cmd_generate() {
    logger_info "--- STARTING MODE: GENERATE (Light-Touch) ---"
    
    if [ ! -f "$KOMETA_CONFIG" ]; then
        logger_error "Main configuration file not found: $KOMETA_CONFIG"
        exit 1
    fi

    local default_keys=("selection_count" "visible_library_active" "visible_library_inactive" "visible_home_active" "visible_home_inactive" "visible_shared_active" "visible_shared_inactive")
    local -A default_vals=(
        ["selection_count"]="1"
        ["visible_library_active"]="true"
        ["visible_library_inactive"]="false"
        ["visible_home_active"]="true"
        ["visible_home_inactive"]="false"
        ["visible_shared_active"]="true"
        ["visible_shared_inactive"]="false"
    )

    while IFS= read -r lib; do
        [[ -z "$lib" ]] && continue
        
        logger_info "Analyzing library: $lib"
        local safe_lib_name
        safe_lib_name=$(sanitize_filename "$lib")
        local ini_file="$BASE_CONFIG_PATH/_khm_index_${safe_lib_name}.ini"
        
        unset existing_cols existing_defaults
        local -A existing_cols=()
        local -A existing_defaults=()
        
        # 1. READ EXISTING CONTENT TO FIND WHAT IS MISSING
        if [ -f "$ini_file" ]; then
            local current_block=""
            while IFS= read -r line || [[ -n "$line" ]]; do
                local trimmed
                trimmed=$(echo "$line" | sed "s/^[ \t]*//;s/[ \t]*$//")
                
                if [[ "$trimmed" =~ ^\[(.*)\]$ ]]; then
                    current_block="${BASH_REMATCH[1]}"
                    continue
                fi
                
                [[ -z "$trimmed" || "$trimmed" =~ ^# ]] && continue
                
                if [[ "$current_block" == "default:settings" || "$current_block" == "all:settings" ]]; then
                    if [[ "$trimmed" =~ ^([^=]+)= ]]; then
                        existing_defaults["${BASH_REMATCH[1]}"]=1
                    fi
                elif [[ "$current_block" != *:settings ]]; then
                    existing_cols["$trimmed"]=1
                fi
            done < "$ini_file"
        fi

        # 2. IDENTIFY MISSING DEFAULT SETTINGS
        local -a missing_defaults=()
        for k in "${default_keys[@]}"; do
            if [[ -z "${existing_defaults[$k]}" ]]; then
                missing_defaults+=("$k=${default_vals[$k]}")
            fi
        done

        # 3. IDENTIFY NEW COLLECTIONS
        local -a new_cols=()
        while IFS= read -r file_path; do
            [[ -z "$file_path" ]] && continue
            
            local base_file
            base_file=$(basename "$file_path")
            local full_path="$BASE_CONFIG_PATH/$base_file"
            
            if [ -f "$full_path" ]; then
                while IFS= read -r col; do
                    [[ -z "$col" || "$col" == "null" ]] && continue
                    
                    if [[ -z "${existing_cols["$col"]}" ]]; then
                        new_cols+=("$col")
                        existing_cols["$col"]=1
                    fi
                done < <(yq e ".collections | keys | .[]" "$full_path" 2>/dev/null)
            fi
        done < <(yq e ".libraries.[\"$lib\"].collection_files[] | select(.file != null) | .file" "$KOMETA_CONFIG" 2>/dev/null)

        # 4. APPLY CHANGES (ONLY IF NEEDED)
        if [[ ${#missing_defaults[@]} -eq 0 && ${#new_cols[@]} -eq 0 ]]; then
            logger_info "Index is up to date. No modifications needed."
            continue
        fi

        if [ "$DRY_RUN" = true ]; then
            logger_info "[DRY-RUN] Index $ini_file would be patched."
            continue
        fi

        local tmp_ini="${ini_file}.tmp"
        > "$tmp_ini"

        # Inject missing data while preserving exactly user's file structure
        if [ -f "$ini_file" ]; then
            while IFS= read -r line || [[ -n "$line" ]]; do
                echo "$line" >> "$tmp_ini"
                
                local trimmed
                trimmed=$(echo "$line" | sed "s/^[ \t]*//;s/[ \t]*$//")
                
                # Inject missing defaults right under [default:settings]
                if [[ "$trimmed" == "[default:settings]" || "$trimmed" == "[all:settings]" ]]; then
                    for md in "${missing_defaults[@]}"; do
                        echo "$md" >> "$tmp_ini"
                        logger_debug "  -> Injected missing default setting: $md"
                    done
                    missing_defaults=() 
                fi
                
                # Inject new collections right under [unassigned]
                if [[ "$trimmed" == "[unassigned]" ]]; then
                    for nc in "${new_cols[@]}"; do
                        echo "$nc" >> "$tmp_ini"
                        logger_info "  -> Added new collection: $nc"
                    done
                    new_cols=() 
                fi
            done < "$ini_file"
        fi

        # If [default:settings] didn't exist at all, append it at the end
        if [[ ${#missing_defaults[@]} -gt 0 ]]; then
            echo -e "\n[default:settings]" >> "$tmp_ini"
            for md in "${missing_defaults[@]}"; do
                echo "$md" >> "$tmp_ini"
                logger_debug "  -> Added missing default setting: $md"
            done
        fi

        # If [unassigned] didn't exist at all, append it at the end
        if [[ ${#new_cols[@]} -gt 0 ]]; then
            echo -e "\n[unassigned]" >> "$tmp_ini"
            for nc in "${new_cols[@]}"; do
                echo "$nc" >> "$tmp_ini"
                logger_info "  -> Added new collection: $nc"
            done
        fi

        mv "$tmp_ini" "$ini_file"
        logger_info "Index successfully patched: $ini_file"
        
    done < <(yq e ".libraries | keys | .[]" "$KOMETA_CONFIG" 2>/dev/null)
}

# --- APPLY MODE (Randomization Application) ---

cmd_apply() {
    logger_info "--- STARTING MODE: APPLY ---"
    
    if [ ! -f "$KOMETA_CONFIG" ]; then
        logger_error "Main configuration file not found: $KOMETA_CONFIG"
        exit 1
    fi

    while IFS= read -r lib; do
        [[ -z "$lib" ]] && continue
        
        logger_info "Processing library: $lib"
        local safe_lib_name
        safe_lib_name=$(sanitize_filename "$lib")
        local ini_file="$BASE_CONFIG_PATH/_khm_index_${safe_lib_name}.ini"
        
        if [ ! -f "$ini_file" ]; then
            logger_warn "No index found ($ini_file). Please run generate mode first."
            continue
        fi

        unset settings group_members col_to_group
        local -A settings
        local -A group_members
        local -A col_to_group
        
        settings["default:selection_count"]="1"
        settings["default:visible_library_active"]="true"
        settings["default:visible_library_inactive"]="false"
        settings["default:visible_home_active"]="true"
        settings["default:visible_home_inactive"]="false"
        settings["default:visible_shared_active"]="true"
        settings["default:visible_shared_inactive"]="false"

        local current_group=""
        local current_section_type="members"

        while IFS= read -r line || [[ -n "$line" ]]; do
            line=$(echo "$line" | sed "s/^[ \t]*//;s/[ \t]*$//")
            [[ -z "$line" || "$line" =~ ^# ]] && continue
            
            if [[ "$line" =~ ^\[(.*)\]$ ]]; then
                local header="${BASH_REMATCH[1]}"
                if [[ "$header" == "all:settings" ]]; then header="default:settings"; fi

                if [[ "$header" == *:settings ]]; then
                    current_group="${header%:settings}"
                    current_section_type="settings"
                else
                    current_group="$header"
                    current_section_type="members"
                fi
                continue
            fi

            if [[ "$current_section_type" == "settings" ]]; then
                if [[ "$line" =~ ^([^=]+)=(.*)$ ]]; then
                    local key=$(echo "${BASH_REMATCH[1]}" | sed "s/^[ \t]*//;s/[ \t]*$//")
                    local val=$(echo "${BASH_REMATCH[2]}" | sed "s/^[ \t]*//;s/[ \t]*$//")
                    settings["${current_group}:${key}"]="$val"
                fi
            else
                group_members["$current_group"]+="$line|"
                col_to_group["$line"]="$current_group"
            fi
        done < "$ini_file"

        get_setting() {
            local grp="$1"
            local key="$2"
            if [[ -n "${settings["${grp}:${key}"]}" ]]; then
                echo "${settings["${grp}:${key}"]}"
            else
                echo "${settings["default:${key}"]}"
            fi
        }

        unset elected_cols
        local -A elected_cols

        for grp in "${!group_members[@]}"; do
            [[ "$grp" == "unassigned" ]] && continue
            
            IFS='|' read -r -a members_array <<< "${group_members[$grp]}"
            local valid_members=()
            for m in "${members_array[@]}"; do
                [[ -n "$m" ]] && valid_members+=("$m")
            done
            
            local total=${#valid_members[@]}
            local count=$(get_setting "$grp" "selection_count")
            
            if [[ $total -gt 0 ]]; then
                if [[ $count -ge $total ]]; then
                    for col in "${valid_members[@]}"; do
                        elected_cols["$col"]=1
                        logger_debug " -> Elected (count>=total) in [$grp]: $col"
                    done
                else
                    local -A chosen_indices
                    while [[ ${#chosen_indices[@]} -lt $count ]]; do
                        local rand_idx=$(( RANDOM % total ))
                        chosen_indices["$rand_idx"]=1
                    done
                    
                    for idx in "${!chosen_indices[@]}"; do
                        local elected="${valid_members[$idx]}"
                        elected_cols["$elected"]=1
                        logger_debug " -> Elected random in [$grp]: $elected"
                    done
                fi
            fi
        done

        while IFS= read -r file_path; do
            [[ -z "$file_path" ]] && continue
            
            local base_file
            base_file=$(basename "$file_path")
            local full_path="$BASE_CONFIG_PATH/$base_file"
            
            if [ -f "$full_path" ]; then
                local yq_expr=""
                
                while IFS= read -r col; do
                    [[ -z "$col" || "$col" == "null" ]] && continue
                    
                    local grp="${col_to_group["$col"]}"
                    [[ -z "$grp" ]] && continue

                    local state_lib state_home state_shared
                    
                    if [[ "$grp" == "unassigned" || -z "${elected_cols["$col"]}" ]]; then
                        state_lib=$(get_setting "$grp" "visible_library_inactive")
                        state_home=$(get_setting "$grp" "visible_home_inactive")
                        state_shared=$(get_setting "$grp" "visible_shared_inactive")
                    else
                        state_lib=$(get_setting "$grp" "visible_library_active")
                        state_home=$(get_setting "$grp" "visible_home_active")
                        state_shared=$(get_setting "$grp" "visible_shared_active")
                    fi
                    
                    yq_expr+=".collections.[\"$col\"].visible_library = $(format_yq_val "$state_lib") | "
                    yq_expr+=".collections.[\"$col\"].visible_home = $(format_yq_val "$state_home") | "
                    yq_expr+=".collections.[\"$col\"].visible_shared = $(format_yq_val "$state_shared") | "
                    
                done < <(yq e ".collections | keys | .[]" "$full_path" 2>/dev/null)
                
                if [[ -n "$yq_expr" ]]; then
                    yq_expr="${yq_expr% | }" 
                    
                    if [ "$DRY_RUN" = true ]; then
                        logger_info "[DRY-RUN] File $full_path would be modified."
                    else
                        local backup_file="${full_path}.$(date "+%Y%m%d_%H%M").bak"
                        cp -fp "$full_path" "$backup_file"
                        logger_info "Backup created: $backup_file"
                        
                        find "$(dirname "$full_path")" -maxdepth 1 -name "$(basename "$full_path").*.bak" | sort | head -n -$BACKUP_RETENTION_COUNT | xargs -r rm

                        logger_info "Applying modifications to: $full_path"
                        yq e -i "$yq_expr" "$full_path"
                        
                        sed -i "s/\"\(range([^)]*)\)\"/\1/g" "$full_path"
                    fi
                fi
            fi
        done < <(yq e ".libraries.[\"$lib\"].collection_files[] | select(.file != null) | .file" "$KOMETA_CONFIG" 2>/dev/null)
    done < <(yq e ".libraries | keys | .[]" "$KOMETA_CONFIG" 2>/dev/null)
}

# --- MAIN EXECUTOR ---

main() {
    load_env
    parse_args "$@"

    if [ -z "$COMMAND" ]; then
        logger_error "You must specify a command: generate or apply (either via CLI or .env)."
        logger_error "Usage: $0 [generate|apply] [--dry-run] [--debug] [--retention N]"
        exit 1
    fi

    if [ "$DRY_RUN" = true ]; then
        logger_warn "DRY-RUN MODE ACTIVE: No modifications will be written to disk."
    fi

    case "$COMMAND" in
        generate) cmd_generate ;;
        apply) cmd_apply ;;
    esac

    logger_info "Operation completed successfully."
}

main "$@"