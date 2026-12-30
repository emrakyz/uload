#!/usr/bin/env zsh
set -Eeuo pipefail
IFS=$'\n\t'
zmodload -F zsh/stat b:zstat

die() {
    print -ru2 -- "uploader: ${1}"
    exit 1
}

usage() {
    print -r -- 'Usage: uploader.sh [OPTION]... FILE(s)...

Upload files & copy links to the clipboard
For archives, password is copied as the last line

Options:
  -s, --services LIST
      Services to upload separated by commas.
      More then one: Uploaded in parallel
      A service is skipped and reported as failed or
	  if the file is over the limit
      Default: tmp0

        tmp0      https://tmp0.cc       max 2 GB, kept for 30 days
        temp      https://temp.sh       max 4 GB, kept for 3 days
        filebin   https://filebin.net   no size limit, kept for 6 days
                                        anyone with the link can add or
                                        delete files
        gofile    https://gofile.io     no size limit
        all                             every service above

  -n, --name NAME
      File or archive name. It can not contain "/".
      Single file: used exactly as typed; include the extension.
      Archive: ".7z" is added if missing
      Default: the name of the file. For archives, the name of the first
      file without its extension, or the name of the folder.

  -a, --archive
      Compress/encrypt into .7z before the upload. Gets a
      random 32 char password; also hides the file names.
      Archive is created next to the first file and deleted at the end
      Default: off for a single file, always on for several files or a folder

Exit status:
  0  every upload finished
  1  something failed; links of the uploads that finished are still copied

Examples:
  uploader.sh video.mkv
      Upload to tmp0 and keep the name
  uploader.sh -s gofile,temp -n clip.mkv video.mkv
      Upload to two services as clip.mkv
  uploader.sh -a secret.pdf
      Upload secret.7z, protected with a password
  uploader.sh -s all -n my_files photos/ notes.txt
      Upload my_files.7z, with the folder and the file in it, to every service'
}

rand() {
    local r
    r="$(head -c 1024 /dev/urandom | tr -dc "${1}")"
    print -r -- "${r[1,${2}]}"
}

json() {
    [[ "${2}" =~ "\"${1}\" *: *\"?([^\",}]+)" ]] && print -r -- "${match[1]}"
}

up_filebin() {
    local bin
    bin="https://filebin.net/$(rand 'a-z0-9' 20)"
    "${CURL[@]}" -o /dev/null -X POST -gT "${FILE}" \
        --variable "name=${NAME}" \
        --expand-url "${bin}/{{name:url}}"
    print -r -- "${bin}"
}

up_gofile() {
    json downloadPage "$("${CURL[@]}" -F "${FORM}" "https://upload.gofile.io/uploadfile")"
}

up_temp() {
    "${CURL[@]}" -F "${FORM}" "https://temp.sh/upload"
}

up_tmp0() {
    local api="https://tmp0.cc/api/v2/upload" init id chunk i

    ((SIZE > 52428800)) || {
        json fullUrl "$("${CURL[@]}" -F "expires=30d" -F "${FORM}" "${api}")"
        return
    }

    init="$("${CURL[@]}" --data-urlencode "fileName=${NAME}" -d "fileSize=${SIZE}" "${api}/init")"
    id="$(json uploadId "${init}")"
    chunk="$(json chunkSize "${init}")"

    for ((i = 0; i * chunk < SIZE; i++)); do
        dd if="${FILE}" bs="${chunk}" skip="${i}" count=1 iflag=fullblock status=none |
            "${CURL[@]}" --retry 3 -o /dev/null -F "uploadId=${id}" -F "chunkIndex=${i}" \
                -F "chunk=@-;filename=chunk" "${api}/chunk"
    done

    json fullUrl "$("${CURL[@]}" -d "uploadId=${id}" -d "expires=30d" "${api}/complete")"
}

DEPS=(7zz curl dd head mktemp notify-send rm tr wl-copy)
ALL=(${${(ok)functions[(I)up_*]}#up_})
CURL=(curl -f --connect-timeout 10)
FILES=() FIT=() FDS=() LINKS=() FAILED=() MISSING=()
typeset -A MAX=(temp 4294966272 tmp0 2147483648)
typeset -U SERVICES=()
ARCHIVE="" NAME="" PASS=""

while ((${#})); do
    case "${1}" in
        -a | --archive) ARCHIVE=1 ;;
        -s | --services)
            SERVICES+=("${(@s:,:)${2:?missing service list}}")
            shift
            ;;
        -n | --name)
            NAME="${2:?missing name}"
            shift
            ;;
        -h | --help)
            usage
            exit
            ;;
        --)
            shift
            FILES+=("${@}")
            break
            ;;
        -*) die "unknown option: ${1}" ;;
        *) FILES+=("${1}") ;;
    esac
    shift
done

for d in "${DEPS[@]}"; do
    ((${+commands[${d}]})) || MISSING+=("${d}")
done

((!${#MISSING})) || {
    ((${MISSING[(Ie)notify-send]})) || notify-send "Uploader" "Missing dependencies: ${(j:, :)MISSING}" || :
    die "missing dependencies: ${(j:, :)MISSING}"
}

((${#FILES})) || die "no file given"
[[ "${NAME}" != */* ]] || die "name can not contain /"
((${#SERVICES})) || SERVICES=(tmp0)
((!${SERVICES[(Ie)all]})) || SERVICES=("${ALL[@]}")

for s in "${SERVICES[@]}"; do
    ((${ALL[(Ie)${s}]})) || die "unknown service: ${s} (${(j:, :)ALL}, all)"
done

for f in "${FILES[@]}"; do
    [[ -r "${f}" ]] || die "can not read: ${f}"
done

FILE="${FILES[1]:a}"

if [[ -n "${ARCHIVE}" || ${#FILES} -gt 1 || -d "${FILE}" ]]; then
    [[ -n "${NAME}" ]] || { [[ -d "${FILE}" ]] && NAME="${FILE:t}" || NAME="${FILE:t:r}"; }
    NAME="${NAME%.7z}.7z"
    PASS="$(rand 'A-Za-z0-9!@#$%^&*()_+=[]{}|;:,.<>?-' 32)"

    TMP="$(mktemp -d -- "${FILE:h}/.uploader.XXXXXXXXXX")"
    trap 'rm -rf -- "${TMP}"' EXIT
    trap 'exit 130' INT TERM HUP

    FILE="${TMP}/${NAME}"
    7zz a -t7z -m0=lzma2 -mx=9 -md=4g -mfb=273 -ms=on -mhe=on -p"${PASS}" -- "${FILE}" "${FILES[@]}"
else
    NAME="${NAME:-${FILE:t}}"
fi

FORM="file=@\"${${FILE//\\/\\\\}//\"/\\\"}\";filename=\"${${NAME//\\/\\\\}//\"/\\\"}\""
SIZE="$(zstat +size -- "${FILE}")"

for s in "${SERVICES[@]}"; do
    ((SIZE <= ${MAX[${s}]:-${SIZE}})) && FIT+=("${s}") || FAILED+=("${s} (over $(((MAX[${s}] + 1024) >> 30)) GB)")
done

((${#FIT} == 1)) || CURL+=(-sS)

for s in "${FIT[@]}"; do
    exec {fd}< <(
        trap - INT
        "up_${s}"
    )
    FDS+=("${fd}")
done

for ((i = 1; i <= ${#FIT}; i++)); do
    read -ru "${FDS[i]}" link || :
    [[ "${link}" == https://* ]] && LINKS+=("${link}") || FAILED+=("${FIT[i]}")
done

((!${#LINKS})) || printf '%s\n%s' "${(F)LINKS}" "${PASS}" | wl-copy

((!${#FAILED})) || {
    notify-send "Uploader" "Upload failed: ${(j:, :)FAILED}${LINKS:+ - the rest is in clipboard}"
    die "failed: ${(j:, :)FAILED}"
}

notify-send "Uploader" "Upload finished - URL/Pass clipboard"
