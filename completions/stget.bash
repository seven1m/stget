_stget() {
    local cur=${COMP_WORDS[COMP_CWORD]} item
    local -a args=("${COMP_WORDS[@]:1:COMP_CWORD-1}")
    COMPREPLY=()
    if [[ ${args[0]} == --device ]]; then
        args=("${args[@]:2}")
    fi
    if [[ ${args[0]} == get ]] && {
        [[ ${#args[@]} == 3 && ${args[1]} != */* ]] ||
        [[ ${#args[@]} == 2 && ${args[1]} == */* ]]
    }; then
        while IFS= read -r item; do
            COMPREPLY+=("$(printf '%q' "$item")/")
        done < <(compgen -d -- "$cur")
        return
    fi
    while IFS= read -r item; do
        [[ -n $item ]] || continue
        printf -v item '%q' "$item"
        [[ $item == */ ]] || item="$item "
        COMPREPLY+=("$item")
    done < <(SYNC_TIMEOUT=5 "${COMP_WORDS[0]}" __complete "${COMP_WORDS[@]:1:COMP_CWORD-1}" "$cur" 2>/dev/null)
}
complete -o nospace -F _stget stget
