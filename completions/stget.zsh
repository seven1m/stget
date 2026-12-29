#compdef stget
_stget() {
    local -a args candidates dirs items
    local item
    args=("${words[@]:1:$((CURRENT-2))}")
    [[ $args[1] == --device ]] && args=("${args[@]:2}")
    if [[ $args[1] == get ]] && {
        [[ $#args == 3 && $args[2] != */* ]] ||
        [[ $#args == 2 && $args[2] == */* ]]
    }; then
        _files -/
        return
    fi
    candidates=("${(@f)$(SYNC_TIMEOUT=5 "${words[1]}" __complete "${words[@]:1:$((CURRENT-2))}" "$PREFIX" 2>/dev/null)}")
    for item in "${candidates[@]}"; do
        [[ -n $item ]] || continue
        if [[ $item == */ ]]; then
            dirs+=("${item%/}")
        else
            items+=("$item")
        fi
    done
    (( $#dirs )) && compadd -S / -q -- "${dirs[@]}"
    (( $#items )) && compadd -- "${items[@]}"
    return 0
}
compdef _stget stget
