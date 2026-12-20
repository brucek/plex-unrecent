#!/usr/bin/env bash

set -euo pipefail

SCRIPT_DIRECTORY="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../plex-unrecent
source "$SCRIPT_DIRECTORY/../plex-unrecent"

failures=0

assert_equal() {
    local expected="$1" actual="$2" description="$3"
    if [[ "$expected" == "$actual" ]]; then
        printf 'ok - %s\n' "$description"
    else
        printf 'not ok - %s (expected %q, got %q)\n' "$description" "$expected" "$actual" >&2
        failures=$((failures + 1))
    fi
}

assert_file_missing() {
    local path="$1" description="$2"
    if [[ ! -e "$path" ]]; then
        printf 'ok - %s\n' "$description"
    else
        printf 'not ok - %s (%s exists)\n' "$description" "$path" >&2
        failures=$((failures + 1))
    fi
}

test_normalization_and_distance() {
    assert_equal 'godfather' "$(normalize_title 'The Godfather!')" 'normalization drops leading article and punctuation'
    assert_equal 'allladiesdoit' "$(normalize_title 'All Ladies Do It')" 'normalization drops whitespace'
    assert_equal '1' "$(levenshtein_distance 'godfathr' 'godfather')" 'Levenshtein distance detects one typo'
}

test_fuzzy_ranking() {
    CANDIDATE_IDS=(1 2 3)
    CANDIDATE_TITLES=('The Godfather' 'The Godfather Part II' 'Goodfellas')
    CANDIDATE_YEARS=(1972 1974 1990)
    CANDIDATE_TYPES=(1 1 1)
    CANDIDATE_LIBRARIES=('Movies' 'Movies' 'Movies')
    rank_matches 'the godfathr'
    assert_equal '0' "$(match_index "${RANKED_MATCHES[0]}")" 'fuzzy ranking chooses the closest typo match'
    assert_equal '11' "$(match_score "${RANKED_MATCHES[0]}")" 'fuzzy ranking reports normalized typo score'
}

test_duplicate_queue_prevention() {
    QUEUE_IDS=()
    QUEUE_TITLES=()
    QUEUE_YEARS=()
    QUEUE_TYPES=()
    QUEUE_LIBRARIES=()
    CANDIDATE_IDS=(42)
    CANDIDATE_TITLES=('Scrubs')
    CANDIDATE_YEARS=(2001)
    CANDIDATE_TYPES=(2)
    CANDIDATE_LIBRARIES=('TV')
    queue_add 0 >/dev/null
    queue_add 0 >/dev/null 2>&1 || true
    assert_equal '1' "${#QUEUE_IDS[@]}" 'queue does not accept an item twice'
}

test_series_descendant_expansion() {
    QUEUE_IDS=(100)
    QUEUE_TITLES=('Example Show')
    QUEUE_YEARS=(2020)
    QUEUE_TYPES=(2)
    QUEUE_LIBRARIES=('TV')
    readonly_query() {
        printf '100%s2\n101%s3\n102%s3\n201%s4\n202%s4\n203%s4\n' \
            "$FIELD_SEPARATOR" "$FIELD_SEPARATOR" "$FIELD_SEPARATOR" "$FIELD_SEPARATOR" "$FIELD_SEPARATOR" "$FIELD_SEPARATOR"
    }
    expand_queue
    assert_equal '6' "${#EXPANDED_IDS[@]}" 'series expansion includes show, seasons, and episodes'
    assert_equal '2' "${SERIES_SEASON_COUNTS[100]}" 'series expansion counts seasons'
    assert_equal '3' "${SERIES_EPISODE_COUNTS[100]}" 'series expansion counts episodes'
}

test_backup_retention() {
    local test_directory
    test_directory="$(mktemp -d)"
    DB_DIRECTORY="$test_directory"
    DB_FILENAME='test.db'
    BACKUP_RETENTION=2
    touch "$test_directory/test.db.before-unrecent-20260101-000000"
    touch "$test_directory/test.db.before-unrecent-20260101-000000-wal"
    touch "$test_directory/test.db.before-unrecent-20260102-000000"
    touch "$test_directory/test.db.before-unrecent-20260103-000000"
    prune_backups
    assert_file_missing "$test_directory/test.db.before-unrecent-20260101-000000" 'retention removes oldest primary backup'
    assert_file_missing "$test_directory/test.db.before-unrecent-20260101-000000-wal" 'retention removes matching WAL companion'
    assert_equal '2' "$(find "$test_directory" -maxdepth 1 -type f ! -name '*-wal' | wc -l | tr -d ' ')" 'retention keeps requested primary backup count'
    rm -rf -- "$test_directory"
}

test_edition_labels() {
    local F="$FIELD_SEPARATOR" rows
    rows="$(printf '%s\n' \
        "10${F}Apocalypse Now${F}1979${F}1${F}Movies${F}Final Cut${F}300${F}/media/movies/Apocalypse Now (1979) {edition-Final Cut}/a.mkv" \
        "11${F}Apocalypse Now${F}1979${F}1${F}Movies${F}${F}200${F}/media/movies/Apocalypse Now (1979) {edition-Redux}/b.mkv" \
        "12${F}Apocalypse Now${F}1979${F}1${F}Movies${F}${F}100${F}/media/movies/Apocalypse Now (1979)/Apocalypse Now (1979) Theatrical.mkv" \
        "13${F}Heat${F}1995${F}1${F}Movies${F}${F}400${F}/media/movies/Heat (1995)/Heat (1995).mkv" \
        "14${F}Heat${F}1995${F}1${F}Movies${F}${F}50${F}/media/movies/Heat (1995)/Heat (1995) 4K.mkv" \
        "20${F}Scrubs${F}2001${F}2${F}TV${F}${F}500${F}")"
    parse_candidate_rows "$rows"
    assert_equal 'Apocalypse Now (1979) {Final Cut}' "$(candidate_label 0)" 'edition comes from Plex edition title'
    assert_equal 'Apocalypse Now (1979) {Redux}' "$(candidate_label 1)" 'edition falls back to {edition-...} in the path'
    assert_equal 'Apocalypse Now (1979)' "$(candidate_label 2)" 'unique untagged version keeps a plain label'
    assert_equal 'Heat (1995) {Heat (1995).mkv}' "$(candidate_label 3)" 'untagged duplicates show their file name'
    assert_equal 'Heat (1995) {Heat (1995) 4K.mkv}' "$(candidate_label 4)" 'untagged duplicates are distinguishable'
    assert_equal 'Scrubs (2001)' "$(candidate_label 5)" 'series have no edition'

    assert_equal '3 0 1' "$(latest_movie_indexes 3 | tr '\n' ' ' | sed 's/ $//')" 'latest list is movies only, newest first'
    assert_equal '5' "$(latest_movie_indexes 10 | wc -l | tr -d ' ')" 'latest list stops at the number of movies'

    QUEUE_IDS=(); QUEUE_TITLES=(); QUEUE_YEARS=(); QUEUE_TYPES=(); QUEUE_LIBRARIES=(); QUEUE_EDITIONS=()
    queue_add 1 >/dev/null
    assert_equal 'Apocalypse Now (1979) {Redux}' "$(queue_label 0)" 'queue keeps the edition'
    assert_equal '1' "$(show_latest_movies 3 </dev/null 2>/dev/null | grep -c '(queued)')" 'latest list marks queued movies'
}

set_candidates() {
    local title
    CANDIDATE_IDS=(); CANDIDATE_TITLES=(); CANDIDATE_YEARS=(); CANDIDATE_TYPES=()
    CANDIDATE_LIBRARIES=(); CANDIDATE_EDITIONS=(); CANDIDATE_ADDED=()
    QUEUE_IDS=(); QUEUE_TITLES=(); QUEUE_YEARS=(); QUEUE_TYPES=(); QUEUE_LIBRARIES=(); QUEUE_EDITIONS=()
    for title in "$@"; do
        CANDIDATE_IDS+=("$((${#CANDIDATE_IDS[@]} + 1))")
        CANDIDATE_TITLES+=("$title")
        CANDIDATE_YEARS+=(2000)
        CANDIDATE_TYPES+=(1)
        CANDIDATE_LIBRARIES+=('Movies')
        CANDIDATE_EDITIONS+=('')
        CANDIDATE_ADDED+=("$((1000 + ${#CANDIDATE_IDS[@]}))")
    done
}

top_match() {
    rank_matches "$1"
    printf '%s %s' "$(match_score "${RANKED_MATCHES[0]}")" "${CANDIDATE_TITLES[$(match_index "${RANKED_MATCHES[0]}")]}"
}

test_partial_search() {
    local wanted='Water Drops on Burning Rocks'
    set_candidates 'The Waterboy' 'The Waterdance' 'War Dogs' 'Paterson' "$wanted" '1883' 'Toy Story 3' "Schindler's List"
    assert_equal "10 $wanted" "$(top_match 'water drops')" 'start of a title finds it'
    assert_equal "10 $wanted" "$(top_match 'water dro')" 'unfinished last word finds the title'
    assert_equal "15 $wanted" "$(top_match 'burning rocks')" 'phrase inside a title finds it'
    assert_equal "20 $wanted" "$(top_match 'rocks water')" 'words in any order find the title'
    assert_equal "25 $wanted" "$(top_match 'waterdrops')" 'missing space still finds the title'
    assert_equal "30 $wanted" "$(top_match 'watr drops')" 'typo in a partial title still finds it'
    assert_equal '15 Toy Story 3' "$(top_match '3')" 'single character matches a whole word only'
    assert_equal "10 Schindler's List" "$(top_match 'schindlers')" 'apostrophes are ignored'
    set_candidates 'Heat Wave' 'Heat' 'Heat Lightning'
    assert_equal '0 Heat' "$(top_match 'heat')" 'exact title beats longer titles'
    rank_matches heat
    assert_equal 'Heat Lightning' "${CANDIDATE_TITLES[$(match_index "${RANKED_MATCHES[1]}")]}" 'equal matches list the newest added first'
}

test_large_library_pipes() {
    local number output
    local -a titles=()
    for ((number = 1; number <= 20000; number++)); do
        titles+=("A fairly long movie title number $number")
    done
    set_candidates "${titles[@]}"
    output="$(latest_movie_indexes 3 2>&1)"
    assert_equal $'19999\n19998\n19997' "$output" 'latest list has no broken pipe on a large library'
    output="$(rank_matches '!!' 2>&1 || true)"
    assert_equal '' "$output" 'empty search has no broken pipe on a large library'
}

test_interactive_commands() {
    local output
    set_candidates 'Alpha' 'Beta' 'Gamma'
    output="$(printf '?\nquit\n' | run_interactive 2>&1)"
    assert_equal '2' "$(grep -c 'Enter a movie/series title' <<< "$output")" '? prints the instructions again'
    output="$(printf 'list\n1\n9\n2 3\n\ncur\nquit\n' | run_interactive 2>&1)"
    assert_equal '3' "$(grep -c '^Added: ' <<< "$output")" 'list keeps adding until an empty line'
    assert_equal '1' "$(grep -c 'Current queue' <<< "$output")" 'empty line in list returns to the main prompt'
}

test_partial_search
test_large_library_pipes
test_interactive_commands
test_normalization_and_distance
test_edition_labels
test_fuzzy_ranking
test_duplicate_queue_prevention
test_series_descendant_expansion
test_backup_retention

if ((failures > 0)); then
    exit 1
fi
printf 'All offline tests passed.\n'
