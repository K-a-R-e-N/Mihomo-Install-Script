#!/bin/bash
# ==============================================================================
#   mihomoutil — панель управления MihomoUtil
#   Ставится установщиком Mihomo-setup.sh. Обновление: mihomoutil --update
# ==============================================================================
# === START_OF_UTIL ===
CY=$'\033[1;36m'
GR=$'\033[1;32m'
YL=$'\033[1;33m'
RD=$'\033[1;31m'
DM=$'\033[0;90m'
RS=$'\033[0m'
BG=$'\033[1;38;5;16;107m'
# Цвета главного меню (по образцу): WT — белый, BW — жирно-белый, GY — серый,
# HDR — чёрный текст на ярко-белом (плашки секций)
WT=$'\033[0;37m'
BW=$'\033[1;37m'
GY=$'\033[0;90m'
HDR=$'\033[1;38;5;16;107m'

REPO_UTIL="https://raw.githubusercontent.com/K-a-R-e-N/Mihomo-Install-Script/main/mihomoutil.sh"
REPO_API="https://api.github.com/repos/K-a-R-e-N/Mihomo-Install-Script/commits?path=mihomoutil.sh&per_page=1"
REPO_SETTINGS="https://raw.githubusercontent.com/K-a-R-e-N/Mihomo-Install-Script/main/settings.env"
SETTINGS_LOCAL="/etc/mihomo/settings.env"
# Резервный адрес генератора WARP; актуальный живёт в settings.env на GitHub
WARP_GENERATOR_URL="https://generator-config-warp.vercel.app"

CONF=/etc/mihomo
SLOT1=$CONF/warp_1.yaml
SLOT2=$CONF/warp_2.yaml
SLOT3=$CONF/warp_3.yaml
SLOT4=$CONF/warp_4.yaml
SLOT5=$CONF/warp_5.yaml
LINK=$CONF/warp.yaml
RULES=$CONF/rules.yaml
CFGS=$CONF/config.yaml
UTIL_FILE=/usr/local/bin/mihomoutil
ERR_COUNT_FILE=/tmp/mihomo_err_count
LAST_ERR_FILE=/tmp/mihomo_last_err
INFORMER=/etc/profile.d/mihomoutil_motd.sh
PROXY_PORT=7890

if [ "$EUID" -ne 0 ]; then exec sudo "$0" "$@"; fi

[ -f "$ERR_COUNT_FILE" ] || echo "0" > "$ERR_COUNT_FILE"
[ -f "$LAST_ERR_FILE" ] || echo "Ошибок нет" > "$LAST_ERR_FILE"

# --- Миграция старых слотов (warp_primary/warp_backup -> warp_1/warp_2) ---
if [ -f "$CONF/warp_primary.yaml" ] && [ ! -s "$SLOT1" ]; then
    mv -f "$CONF/warp_primary.yaml" "$SLOT1" 2>/dev/null
fi
if [ -f "$CONF/warp_backup.yaml" ] && [ ! -s "$SLOT2" ]; then
    mv -f "$CONF/warp_backup.yaml" "$SLOT2" 2>/dev/null
fi
if [ ! -s "$SLOT1" ]; then
    printf 'proxies:\n  - name: "EMPTY-SLOT-1"\n    type: socks5\n    server: 127.0.0.1\n    port: 1\n' > "$SLOT1"
fi
if [ -L "$LINK" ] && [ ! -e "$LINK" ]; then
    for _i in 1 2 3 4 5; do
        if [ -s "$CONF/warp_${_i}.yaml" ] && ! grep -q "EMPTY-SLOT" "$CONF/warp_${_i}.yaml" 2>/dev/null; then
            ln -sfn "$CONF/warp_${_i}.yaml" "$LINK"; break
        fi
    done
    if [ ! -e "$LINK" ]; then ln -sfn "$SLOT1" "$LINK"; fi
fi

function RU2EN {
    printf '%s' "$1" | sed 's|[йЙ]|q|g; s|[цЦ]|w|g; s|[уУ]|e|g; s|[кК]|r|g; s|[еЕ]|t|g; s|[нН]|y|g; s|[гГ]|u|g; s|[шШ]|i|g; s|[щЩ]|o|g; s|[зЗ]|p|g; s|[хХ]|[|g; s|[ъЪ]|]|g; s|[фФ]|a|g; s|[ыЫ]|s|g; s|[вВ]|d|g; s|[аА]|f|g; s|[пП]|g|g; s|[рР]|h|g; s|[оО]|j|g; s|[лЛ]|k|g; s|[дД]|l|g; s|[яЯ]|z|g; s|[чЧ]|x|g; s|[сС]|c|g; s|[мМ]|v|g; s|[иИ]|b|g; s|[тТ]|n|g; s|[ьЬ]|m|g'
}

function charlen {
    local s="$1"
    local LC_ALL=C LANG=C
    local bytes=${#s}
    local cont
    cont=$(printf '%s' "$s" | od -An -tx1 | tr -s ' ' '\n' | grep -cE '^[89ab][0-9a-f]$')
    echo $(( bytes - cont ))
}

function FrameTitle {
    local t="$1" w=80 len pad pad2 sp1 sp2 fill blank
    len=$(charlen "$t")
    pad=$(( (w - 2 - len) / 2 )); [ "$pad" -lt 0 ] && pad=0
    pad2=$(( w - 2 - len - pad ))
    sp1=$(printf '%*s' "$pad" '')
    sp2=$(printf '%*s' "$pad2" '')
    fill=""
    if [ $((w-2)) -gt 0 ]; then fill=$(printf '%.0s▒' $(seq 1 $((w-2)))); fi
    blank=$(printf '%*s' "$((w-2))" '')
    echo -e "${CY}╔${fill}╗${RS}"
    echo -e "${CY}║${RS}${BG}${blank}${RS}${CY}║${RS}"
    echo -e "${CY}║${RS}${BG}${sp1}${t}${sp2}${RS}${CY}║${RS}"
    echo -e "${CY}║${RS}${BG}${blank}${RS}${CY}║${RS}"
    echo -e "${CY}╚${fill}╝${RS}"
}

function is_filled { [ -s "$1" ] && ! grep -q "EMPTY-SLOT" "$1" 2>/dev/null && grep -qE 'private-key[[:space:]]*:|server[[:space:]]*:' "$1" 2>/dev/null; }
function svc_on { systemctl is-active --quiet mihomo 2>/dev/null; }
function auto_on { systemctl is-enabled mihomo 2>/dev/null | grep -q enabled; }
function active_slot {
    local l=$(readlink "$LINK" 2>/dev/null)
    case "$l" in
        *warp_1*|*warp_primary*) echo 1 ;;
        *warp_2*|*warp_backup*) echo 2 ;;
        *warp_3*) echo 3 ;;
        *warp_4*) echo 4 ;;
        *warp_5*) echo 5 ;;
        *) echo 1 ;;
    esac
}

function domains_list {
    sed -n "s/.*DOMAIN-SUFFIX,\([^']*\).*/\1/p" "$RULES" 2>/dev/null
}
function restart_q { systemctl restart mihomo > /dev/null 2>&1; }

# --- Файлы состояния автоподбора и замок ручных проверок ---
TEST_LOCK=/tmp/mihomo_test_lock
AUTO_PAUSE=/tmp/mihomo_autopause
AUTO_LAST_TRY=/tmp/mihomo_autolast
# --- Память о последней проверке профилей: 1=работает, 0=нет, нет записи=не проверялся ---
SLOT_STATUS_FILE=$CONF/.slot_status
SLOT_STATUS_TIME=$CONF/.slot_checked
# --- Перенос памяти статусов из /tmp (старое расположение) ---
if [ -f /tmp/mihomo_slot_status ] && [ ! -f "$SLOT_STATUS_FILE" ]; then
    mv -f /tmp/mihomo_slot_status "$SLOT_STATUS_FILE" 2>/dev/null
fi

function save_slot_status {
    [ -f "$SLOT_STATUS_FILE" ] || : > "$SLOT_STATUS_FILE"
    sed -i "/^$1=/d" "$SLOT_STATUS_FILE" 2>/dev/null
    printf '%s=%s\n' "$1" "$2" >> "$SLOT_STATUS_FILE"
    date '+%d.%m %H:%M' > "$SLOT_STATUS_TIME" 2>/dev/null
}
function clear_slot_status { sed -i "/^$1=/d" "$SLOT_STATUS_FILE" 2>/dev/null; }
function get_slot_status { sed -n "s/^$1=//p" "$SLOT_STATUS_FILE" 2>/dev/null | head -n1; }

function pause_autoswitch { touch "$AUTO_PAUSE" 2>/dev/null; }
function resume_autoswitch { rm -f "$AUTO_PAUSE" "$AUTO_LAST_TRY" 2>/dev/null; }

# --- Мёртвые домены: не отвечают ни через туннель, ни напрямую ---
DEAD_FILE=$CONF/.dead_domains
function is_dead { grep -qxF -- "$1" "$DEAD_FILE" 2>/dev/null; }
function mark_dead {
    [ -f "$DEAD_FILE" ] || : > "$DEAD_FILE"
    grep -qxF -- "$1" "$DEAD_FILE" 2>/dev/null || printf '%s\n' "$1" >> "$DEAD_FILE"
}
function unmark_dead {
    [ -f "$DEAD_FILE" ] || return
    local tmp=$(mktemp)
    grep -vxF -- "$1" "$DEAD_FILE" > "$tmp" 2>/dev/null
    mv -f "$tmp" "$DEAD_FILE"
    [ -s "$DEAD_FILE" ] || rm -f "$DEAD_FILE"
}

# --- Жив ли домен напрямую (мимо туннеля) ---
function domain_direct_alive {
    local code=$(curl -4 -s -o /dev/null -w "%{http_code}" --connect-timeout 4 --max-time 8 "https://$1" 2>/dev/null)
    [ "$code" = "200" ] || [ "$code" = "301" ] || [ "$code" = "302" ] || [ "$code" = "403" ] || [ "$code" = "405" ]
}

# --- Опрос всех доменов через туннель: живые / мёртвые / сбойные ---
# Результаты в LIVE_N, DEAD_N, FAIL_N, TOTAL_N; код 10 — список пуст
function poll_tunneled_sites {
    local doms=() d i code pid pids=()
    LIVE_N=0; DEAD_N=0; FAIL_N=0; TOTAL_N=0
    while IFS= read -r d; do [ -n "$d" ] && doms+=("$d"); done < <(domains_list)
    TOTAL_N=${#doms[@]}
    [ "$TOTAL_N" -eq 0 ] && return 10
    rm -f /tmp/mihomo_vc_* 2>/dev/null
    for i in "${!doms[@]}"; do
        (
            code=$(curl -4 -s -o /dev/null -w "%{http_code}" --socks5-hostname 127.0.0.1:$PROXY_PORT \
                --connect-timeout 5 --max-time 10 "https://${doms[$i]}" 2>/dev/null)
            printf '%s\t%s' "$code" "${doms[$i]}" > "/tmp/mihomo_vc_$i" 2>/dev/null
        ) &
        pids+=("$!")
    done
    for pid in "${pids[@]}"; do wait "$pid" 2>/dev/null; done
    for i in "${!doms[@]}"; do
        code=$(cut -f1 "/tmp/mihomo_vc_$i" 2>/dev/null)
        d=$(cut -f2 "/tmp/mihomo_vc_$i" 2>/dev/null)
        case "$code" in
            200|301|302|403|405) LIVE_N=$((LIVE_N+1)); unmark_dead "$d" ;;
            "")
                if domain_direct_alive "$d"; then
                    DEAD_N=$((DEAD_N+1)); mark_dead "$d"
                else
                    FAIL_N=$((FAIL_N+1)); unmark_dead "$d"
                fi ;;
            *) FAIL_N=$((FAIL_N+1)); unmark_dead "$d" ;;
        esac
    done
    rm -f /tmp/mihomo_vc_* 2>/dev/null
    return 0
}

# --- Проверка живого интернета напрямую (мимо туннеля) ---
function check_internet {
    curl -4 -s -o /dev/null --connect-timeout 4 "https://www.gstatic.com/generate_204" 2>/dev/null
}

# --- Жив ли АКТИВНЫЙ профиль: тест до 3 доменов списка через туннель ---
function profile_alive {
    local cnt=0 d code pids="" n=0 domains
    domains=$(domains_list | while IFS= read -r d; do is_dead "$d" || printf '%s\n' "$d"; done)
    [ -z "$domains" ] && return 1
    for d in $domains; do
        cnt=$((cnt+1)); [ "$cnt" -gt 3 ] && break
        {
            code=$(curl -4 -s -o /dev/null -w "%{http_code}" --socks5-hostname 127.0.0.1:$PROXY_PORT --connect-timeout 4 "https://$d" 2>/dev/null)
            [ "$code" = "200" ] || [ "$code" = "301" ] || [ "$code" = "302" ] || [ "$code" = "403" ] || [ "$code" = "405" ]
        } &
        pids="$pids $!"
    done
    for p in $pids; do
        if wait "$p" 2>/dev/null; then n=1; fi
    done
    [ "$n" = "1" ]
}
function get_act {
    local _a
    read -rp "  ${BW}Действие:${RS} " _a
    _a=$(RU2EN "$_a")
    printf '%s' "$_a"
}
function pause { local _p; echo -n "Нажмите Enter для возврата..."; read _p; }

# --- Анимация ожидания: печатает точки, пока идёт проверка профиля ---
PROGRESS_PID=""
function start_progress {
    local msg="$1"
    ( while :; do for s in ⠋ ⠙ ⠹ ⠸ ⠼ ⠴ ⠦ ⠧ ⠇ ⠏; do printf '\r\033[K%s %s' "$msg" "$s"; sleep 0.12; done; done ) & PROGRESS_PID=$!
}
function stop_progress {
    [ -n "$PROGRESS_PID" ] && kill "$PROGRESS_PID" 2>/dev/null
    wait "$PROGRESS_PID" 2>/dev/null
    PROGRESS_PID=""
    printf '\r\033[K'
}
function empty_slot_content {
    printf 'proxies:\n  - name: "EMPTY-SLOT-%s"\n    type: socks5\n    server: 127.0.0.1\n    port: 1\n' "$1"
}
function BackgroundWatchdog {
    while true; do
        [ -f "$RULES" ] || { sleep 5; continue; }
        # замок ручных проверок (свежее 5 минут) — сторож молчит
        if [ -f "$TEST_LOCK" ] && [ $(( $(date +%s) - $(stat -c %Y "$TEST_LOCK" 2>/dev/null || echo 0) )) -lt 300 ]; then
            sleep 5; continue
        fi
        local domains_all=$(domains_list) domains="" d code
        for d in $domains_all; do is_dead "$d" || domains="$domains $d"; done
        if [ -z "${domains// /}" ]; then echo "0" > "$ERR_COUNT_FILE"; sleep 5; continue; fi
        local current_errors=0 last_failed_domain=""
        for d in $domains; do
            code=$(curl -4 -s -o /dev/null -w "%{http_code}" --socks5-hostname 127.0.0.1:$PROXY_PORT --connect-timeout 3 "https://$d" 2>/dev/null)
            if [ "$code" != "200" ] && [ "$code" != "301" ] && [ "$code" != "302" ] && [ "$code" != "403" ] && [ "$code" != "405" ]; then
                current_errors=$((current_errors + 1)); last_failed_domain="$d"
            else
                unmark_dead "$d"
            fi
            sleep 2
        done
        echo "$current_errors" > "$ERR_COUNT_FILE"
        if [ "$current_errors" -gt 0 ]; then
            echo "$last_failed_domain" > "$LAST_ERR_FILE"
            local n_all=$(echo $domains | wc -w)
            # автоподбор: только при ПОЛНОМ отказе, не на паузе, не чаще раза в час
            if [ "$current_errors" -eq "$n_all" ] && [ ! -f "$AUTO_PAUSE" ] \
               && { [ ! -f "$AUTO_LAST_TRY" ] || [ $(( $(date +%s) - $(cat "$AUTO_LAST_TRY" 2>/dev/null || echo 0) )) -ge 3600 ]; }; then
                date +%s > "$AUTO_LAST_TRY"
                # сначала проверить: жив ли вообще интернет (мимо туннеля)
                if ! check_internet; then sleep 5; continue; fi
                local a=$(active_slot) cand ok=0 newslot="" tried=0 pass
                save_slot_status "$a" 0
                # проход 1: пропускать слоты с памятью "не работал";
                # проход 2 (страховка) — только если в проходе 1 не было ни одного кандидата
                for pass in 1 2; do
                    for cand in 1 2 3 4 5; do
                        [ "$cand" = "$a" ] && continue
                        is_filled "$CONF/warp_${cand}.yaml" || continue
                        if [ "$pass" = "1" ] && [ "$(get_slot_status "$cand")" = "0" ]; then continue; fi
                        tried=$((tried + 1))
                        ln -sfn "$CONF/warp_${cand}.yaml" "$LINK"
                        restart_q
                        sleep 8
                        if profile_alive; then ok=1; save_slot_status "$cand" 1; newslot="$cand"; break; fi
                        save_slot_status "$cand" 0
                    done
                    [ "$ok" = "1" ] && break
                    [ "$pass" = "1" ] && [ "$tried" -gt 0 ] && break
                done
                if [ "$ok" = "1" ]; then
                    echo "0" > "$ERR_COUNT_FILE"
                    echo "Ошибок нет" > "$LAST_ERR_FILE"
                else
                    # ничего не помогло: откат и пауза до ручного вмешательства
                    ln -sfn "$CONF/warp_${a}.yaml" "$LINK"
                    restart_q
                    touch "$AUTO_PAUSE"
                fi
            fi
        else
            echo "Ошибок нет" > "$LAST_ERR_FILE"
        fi
        sleep 5
    done
}


function install_informer {
    cat > "$INFORMER" << 'EOF_INFO'
# Информер MihomoUtil (создается утилитой mihomoutil)
if [ -t 1 ] && [ -n "$PS1" ]; then
  if systemctl is-active --quiet mihomo; then
    s="работает"; mc="\033[92m"
  else
    s="остановлен"; mc="\033[91m"
  fi
  m="обход по списку сайтов"
  if [ "$(grep '^mode:' /etc/mihomo/config.yaml 2>/dev/null | awk '{print $2}')" = "global" ]; then
    m="весь трафик через туннель"
  fi
  printf "\033[1;38;5;208m[Mihomo]\033[0m\n \033[1;37mVPN-туннель:\033[0m ${mc}%s\033[0m, \033[1;36m%s\033[0m \033[0;90m|\033[0m \033[0;36mУправление:\033[0m \033[4;38;5;208mmihomoutil\033[0m\n" "$s" "$m"
fi
EOF_INFO
}

function HelpBody {
    echo -e "  ${CY}Панель управления:${RS} команда mihomoutil (без аргументов)"
    echo ""
    echo -e "  ${DM}── Сайты и режимы ──${RS}"
    echo -e "    --list            Показать текущую таблицу доменов из rules.yaml"
    echo -e "    --add [домен]     Внести адрес в обход (пример: --add google.com)"
    echo -e "    --remove [домен]  Убрать адрес из списка обхода"
    echo -e "    --bulk            Редактировать список одним блоком (вставка списка)"
    echo -e "    --check           Быстрый тест доступности всех сайтов"
    echo -e "    --mode-selective  Режим: обход только по списку сайтов"
    echo -e "    --mode-global     Режим: весь трафик"
    echo ""
    echo -e "  ${DM}── Профили и служба ──${RS}"
    echo -e "    --config-num1..5  Сделать активным Профиль №1-№5"
    echo -e "    --keys-1..5       Ввести/заменить ключи Профиля №1-№5"
    echo -e "    --start / --stop  Запустить / остановить фоновую службу шлюза"
    echo -e "    --enable / --disable  Автозапуск туннеля при загрузке системы"
    echo -e "    --ssh-enable / --ssh-disable  Информер статуса при SSH-входе"
    echo ""
    echo -e "  ${DM}── Обслуживание ──${RS}"
    echo -e "    --update          Обновить панель с GitHub (ядро не переустанавливается)"
    echo -e "    --logs            Живые логи ядра Mihomo в реальном времени"
    echo ""
    echo -e "  ${DM}Подсказка: если забыли переключить раскладку, меню все равно поймет"
    echo -e "  русские буквы — набирайте как есть, ответ придет латиницей.${RS}"
}


function ShowHelp {
    echo -e "${CY}Использование: mihomoutil [АРГУМЕНТ]${RS}"
    echo ""
    HelpBody
}

function HelpScreen {
    clear
    FrameTitle " СПРАВКА ПО УТИЛИТЕ MIHOMOUTIL "
    echo ""
    HelpBody
    echo ""
    pause
}



function AddSiteMenu {
    local nd
    clear
    FrameTitle " ДОБАВЛЕНИЕ ДОМЕНА "
    echo ""
    echo -n "Введите домен для добавления (0 — отмена): "
    read nd
    nd=$(RU2EN "$nd")
    [ "$nd" = "0" ] && return
    if ! printf '%s' "$nd" | grep -qE '^[a-zA-Z0-9][a-zA-Z0-9.-]*$'; then
        echo -e "  ${RD}[ОШИБКА] Некорректный домен — повторите ввод${RS}"
        sleep 2; return
    fi
    if domains_list | grep -qx "$nd"; then
        echo -e "  ${YL}[ВНИМАНИЕ] Домен $nd уже в списке${RS}"
        sleep 2; return
    fi
    local tun_ok=0 tcode yn
    if svc_on; then
        tcode=$(curl -4 -s -o /dev/null -w "%{http_code}" --socks5-hostname 127.0.0.1:$PROXY_PORT --connect-timeout 5 --max-time 10 "https://$nd" 2>/dev/null)
        case "$tcode" in 200|301|302|403) tun_ok=1 ;; esac
    fi
    if ! domain_direct_alive "$nd" && [ "$tun_ok" = "0" ] && svc_on; then
        echo -e "  ${YL}[ВНИМАНИЕ] Домен $nd не отвечает ни через туннель, ни напрямую${RS}"
        echo -n "  Похоже на тестовый адрес. Всё равно добавить? (y/n): "
        read yn; yn=$(RU2EN "$yn")
        if [ "$yn" != "y" ]; then echo -e "  ${DM}Отменено${RS}"; sleep 1; return; fi
    fi
    if ! grep -q '^payload:' "$RULES" 2>/dev/null; then printf 'payload:\n' > "$RULES"; fi
    sed -i "/^payload:/a\\  - 'DOMAIN-SUFFIX,$nd'" "$RULES"
    restart_q
    echo -e "  ${GR}[Готово] Домен $nd добавлен, служба перезапущена${RS}"
    sleep 2
}

function BulkEditMenu {
    local tmp d first added=0 bad=0 dup=0
    clear
    FrameTitle " МАССОВОЕ РЕДАКТИРОВАНИЕ СПИСКА "
    echo ""
    echo -e "  Вставьте список доменов (каждый с новой строки) и завершите вводом ${GR}Ctrl + D${RS}."
    echo -e "  ${YL}Enter${RS} — отмена."
    echo ""
    tmp=$(mktemp)
    local first=""
    if read -r first; then
        first=$(printf '%s' "$first" | tr -d '\r\t ')
        if [ -z "$first" ]; then
            rm -f "$tmp"; echo -e "  ${YL}[Отменено]${RS}"; sleep 2; return
        fi
        printf '%s\n' "$first" > "$tmp"
        cat >> "$tmp" 2>/dev/null
    fi
    if ! grep -q '[^[:space:]]' "$tmp" 2>/dev/null; then
        rm -f "$tmp"; echo -e "  ${YL}[Отменено]${RS}"; sleep 2; return
    fi
    while read -r d; do
        d=$(printf '%s' "$d" | tr -d ' \r')
        [ -z "$d" ] && continue
        d=$(printf '%s' "$d" | sed 's|https\?://||; s|/.*||')
        if ! printf '%s' "$d" | grep -qE '^[a-zA-Z0-9][a-zA-Z0-9.-]*$'; then
            bad=$((bad+1)); continue
        fi
        if domains_list | grep -qx "$d"; then
            dup=$((dup+1)); continue
        fi
        if ! grep -q '^payload:' "$RULES" 2>/dev/null; then printf 'payload:\n' > "$RULES"; fi
        sed -i "/^payload:/a\\  - 'DOMAIN-SUFFIX,$d'" "$RULES"
        added=$((added+1))
    done < "$tmp"
    rm -f "$tmp"
    restart_q
    echo ""
    echo -e "  ${GR}[Готово] Добавлено: $added${RS} | Пропущены дубли: $dup | Некорректные строки: $bad"
    sleep 3
}


function RemoveSiteMenu {
    local nd _ln
    clear
    FrameTitle " УДАЛЕНИЕ ДОМЕНА "
    echo ""
    local n=0 d
    while read -r d; do
        [ -z "$d" ] && continue
        n=$((n+1)); echo -e "   ${GY}(${BW}$n${GY})${RS} ${WT}$d${RS}"
    done < <(domains_list)
    [ "$n" -eq 0 ] && echo -e "   ${RD}Список пуст${RS}"
    echo ""
    echo -n "Номер или домен для удаления (0 — отмена): "
    read nd
    nd=$(RU2EN "$nd")
    [ "$nd" = "0" ] && return
    if printf '%s' "$nd" | grep -qE '^[0-9]+$'; then
        nd=$(domains_list | sed -n "${nd}p")
        [ -z "$nd" ] && { echo -e "  ${RD}[ОШИБКА] Нет такого номера${RS}"; sleep 2; return; }
    fi
    if ! grep -qF "DOMAIN-SUFFIX,$nd'" "$RULES"; then
        echo -e "  ${YL}[ВНИМАНИЕ] Домена $nd нет в списке${RS}"
        sleep 2; return
    fi
    for _ln in $(grep -nF "DOMAIN-SUFFIX,$nd'" "$RULES" | cut -d: -f1 | sort -rn); do sed -i "${_ln}d" "$RULES"; done
    restart_q
    echo -e "  ${GR}[Готово] Домен $nd удален, служба перезапущена${RS}"
    sleep 2
}

function FullCheckMenu {
    clear
    FrameTitle " СПИСОК САЙТОВ В ОБХОДЕ "
    echo ""
    local doms=() d i code up down
    while IFS= read -r d; do [ -n "$d" ] && doms+=("$d"); done < <(domains_list)
    local total=${#doms[@]}
    if [ "$total" -eq 0 ]; then
        echo -e "  ${YL}Список пуст — добавьте домены в пунктах 2 и 3 главного меню${RS}"
        echo ""
        pause; return
    fi
    local replay=1
    while [ "$replay" = "1" ]; do
    replay=0
    rm -f /tmp/mihomo_site_code_* 2>/dev/null
    echo -e "  Опрос сайтов через порт шлюза ${CY}$PROXY_PORT${RS} (VPN-интерфейс)"
    echo -e "  ${DM}Остановить:${RS} ${YL}Q${RS} ${DM}(Esc). Логи ядра:${RS} ${YL}L${RS}"
    echo ""
    for d in "${doms[@]}"; do
        printf '  %-24s %s[ проверка... ]%s\n' "$d" "$GY" "$RS"
    done
    local pids=() p
    for i in "${!doms[@]}"; do
        (
            curl -4 -s -o /dev/null -w "%{http_code}" --socks5-hostname 127.0.0.1:$PROXY_PORT \
                --connect-timeout 6 --max-time 12 "https://${doms[$i]}" > "/tmp/mihomo_site_code_$i" 2>/dev/null
        ) &
        pids+=("$!")
    done
    local stopped=0 done_n=0 key frame=0
    local sp=( '⠋' '⠙' '⠹' '⠸' '⠼' '⠴' '⠦' '⠧' '⠇' '⠏' )
    while :; do
        done_n=0
        for i in "${!doms[@]}"; do
            [ -f "/tmp/mihomo_site_code_$i" ] && done_n=$((done_n+1))
        done
        printf '\r  Проверено: %s из %s %s  ' "$done_n" "$total" "${sp[$frame]}"
        key=""
        read -r -s -n 1 -t 0.25 key || key=""
        case "$key" in
            q|Q|й|Й|$'\e')
                stopped=1
                for p in "${pids[@]}"; do kill "$p" 2>/dev/null; done
                break ;;
            l|L|д|Д)
                for p in "${pids[@]}"; do kill "$p" 2>/dev/null; done
                rm -f /tmp/mihomo_site_code_* 2>/dev/null
                LogsScreen
                replay=1; break ;;
        esac
        [ "$done_n" -eq "$total" ] && break
        frame=$(( (frame+1) % 10 ))
    done
    if [ "$stopped" = "0" ]; then
        for p in "${pids[@]}"; do wait "$p" 2>/dev/null; done
    fi
    [ "$replay" = "1" ] && continue
    local ok_n=0 fails=0 dead_n=0
    for i in "${!doms[@]}"; do
        code=$(cat "/tmp/mihomo_site_code_$i" 2>/dev/null)
        up=$(( total - i ))
        printf '\033[%dA' "$up"
        case "$code" in
            200|301|302|403|405)
                printf '  %-24s %s[ ДОСТУПЕН ]%s\n' "${doms[$i]}" "$GR" "$RS"
                ok_n=$((ok_n+1)); unmark_dead "${doms[$i]}" ;;
            "")
                if [ "$stopped" = "1" ]; then
                    printf '  %-24s %s[ ОСТАНОВЛЕНО ]%s\n' "${doms[$i]}" "$YL" "$RS"
                elif domain_direct_alive "${doms[$i]}"; then
                    printf '  %-24s %s[ МЁРТВ ]%s %s(не отвечает даже напрямую)%s\n' "${doms[$i]}" "$DM" "$RS" "$DM" "$RS"
                    mark_dead "${doms[$i]}"; dead_n=$((dead_n+1))
                else
                    printf '  %-24s %s[ НЕДОСТУПЕН ]%s %s(нет ответа)%s\n' "${doms[$i]}" "$RD" "$RS" "$DM" "$RS"
                    fails=$((fails+1)); unmark_dead "${doms[$i]}"
                fi ;;
            *)
                printf '  %-24s %s[ НЕДОСТУПЕН ]%s %s(HTTP: %s)%s\n' "${doms[$i]}" "$RD" "$RS" "$DM" "$code" "$RS"
                fails=$((fails+1)); unmark_dead "${doms[$i]}" ;;
        esac
        down=$(( total - i - 1 ))
        [ "$down" -gt 0 ] && printf '\033[%dB' "$down"
    done
    rm -f /tmp/mihomo_site_code_* 2>/dev/null
    echo ""
    if [ "$stopped" = "1" ]; then
        echo -e "  ${YL}Остановлено досрочно: проверено $((ok_n+fails+dead_n)) из ${total} сайтов${RS}"
    elif [ "$fails" -gt 0 ]; then
        local live_ok=$(( total - fails - dead_n ))
        if [ "$live_ok" -ge "$fails" ]; then
            echo -e "  ${GR}Итог: туннель работает — доступно ${live_ok} из $((total-dead_n))${RS}"
            [ "$dead_n" -gt 0 ] && echo -e "  ${DM}Мёртвых (не отвечают даже напрямую): ${dead_n}${RS}"
            echo -e "  ${DM}Недоступные — проблема этих сайтов, не туннеля${RS}"
        else
            echo -e "  ${RD}Итог: СБОЕВ $fails из ${total}. Детали — клавиша L (логи)${RS}"
            [ "$dead_n" -gt 0 ] && echo -e "  ${DM}Мёртвых (не отвечают даже напрямую): ${dead_n} — в сбои не учтены${RS}"
        fi
    elif [ "$dead_n" -gt 0 ]; then
        echo -e "  ${GR}Итог: все живые сайты ($((total-dead_n)) из ${total}) доступны${RS}"
        echo -e "  ${DM}Мёртвых в сбои не учтено: ${dead_n}${RS}"
    else
        echo -e "  ${GR}Итог: все ${total} сайтов доступны${RS}"
    fi
    done
    echo ""
    pause
}

function VpnCheckMenu {
    clear
    FrameTitle " ПРОВЕРКА ОБХОДА "
    echo ""
    local a=$(active_slot)
    if ! svc_on; then
        echo -e "  ${RD}Служба шлюза остановлена — туннель не работает${RS}"
        echo -e "  ${YL}Запустите её в пункте 7 (Настройки) и повторите проверку${RS}"
        echo ""
        pause; return
    fi
    # Справка: что показал Cloudflare-trace (на вердикт не влияет)
    start_progress "Проверяю туннель через Cloudflare — профиль №$a"
    local trace warp extip
    trace=$(curl -4 -s --socks5-hostname 127.0.0.1:$PROXY_PORT --connect-timeout 6 --max-time 12 "https://www.cloudflare.com/cdn-cgi/trace" 2>/dev/null)
    warp=$(printf '%s' "$trace" | sed -n 's/^warp=//p' | head -n1)
    extip=$(printf '%s' "$trace" | sed -n 's/^ip=//p' | head -n1)
    stop_progress
    # Главный аргумент — живые сайты из списка (или тестовый запрос, если список пуст)
    local verdict="" live_n=0 dead_n=0 fail_n=0 total_n=0 rc=0
    start_progress "Опрашиваю сайты из списка через туннель"
    poll_tunneled_sites
    rc=$?
    stop_progress
    if [ "$rc" = "10" ]; then
        start_progress "Список пуст — проверяю туннель тестовым запросом"
        if curl -4 -s -o /dev/null --socks5-hostname 127.0.0.1:$PROXY_PORT --connect-timeout 6 --max-time 12 "https://www.gstatic.com/generate_204" 2>/dev/null; then
            verdict="ok"
        fi
        stop_progress
    else
        live_n=$LIVE_N; dead_n=$DEAD_N; fail_n=$FAIL_N; total_n=$TOTAL_N
        [ "$live_n" -gt 0 ] && verdict="ok"
    fi
    local alive_flag=0; [ "$verdict" = "ok" ] && alive_flag=1
    save_slot_status "$a" "$alive_flag"
    echo ""
    if [ "$verdict" = "ok" ]; then
        if [ "$rc" = "10" ]; then
            echo -e "  ${GR}[Готово] Обход работает — туннель отвечает (список сайтов пуст)${RS}"
        else
            echo -e "  ${GR}[Готово] Обход работает — сайты из списка через туннель открываются${RS}"
            echo -e "  Доступно через туннель: ${CY}${live_n} из ${total_n}${RS}"
        fi
        [ "$dead_n" -gt 0 ] && echo -e "  ${DM}Мёртвых (не отвечают даже напрямую): ${dead_n} — в сбои не учтены${RS}"
        if [ "$warp" = "on" ] || [ "$warp" = "plus" ]; then
            [ -n "$extip" ] && echo -e "  Внешний адрес туннеля: ${CY}$extip${RS}"
        else
            echo ""
            echo -e "  ${DM}Примечание: служебный запрос к Cloudflare прошёл мимо туннеля (warp=${warp:-off}).${RS}"
            echo -e "  ${DM}Это не поломка — Cloudflare не входит в список обхода.${RS}"
            echo -e "  ${DM}О работе обхода судите по строке «Доступно через туннель» выше.${RS}"
        fi
    elif [ -z "$trace" ]; then
        echo -e "  ${RD}[ВНИМАНИЕ] Туннель не отвечает — обход не работает${RS}"
        [ "$dead_n" -gt 0 ] && echo -e "  ${DM}Мёртвых (не отвечают даже напрямую): ${dead_n} — в сбои не учтены${RS}"
    else
        if [ "$rc" = "10" ]; then
            echo -e "  ${RD}[ВНИМАНИЕ] Туннель не отвечает — тестовый запрос не прошёл${RS}"
        else
            echo -e "  ${RD}[ВНИМАНИЕ] Обход не работает — сайты из списка через туннель не открываются${RS}"
        fi
        [ "$dead_n" -gt 0 ] && echo -e "  ${DM}Мёртвых (не отвечают даже напрямую): ${dead_n} — в сбои не учтены${RS}"
        if [ "$warp" = "on" ] || [ "$warp" = "plus" ]; then
            echo ""
            echo -e "  ${DM}Примечание: туннель поднят (warp=on), но сайты из списка не отвечают.${RS}"
            echo -e "  ${DM}Подробности — клавиша L (логи): там видно, на каком шаге пропадает связь.${RS}"
        else
            echo ""
            echo -e "  ${DM}Примечание: служебный запрос к Cloudflare прошёл мимо туннеля (warp=${warp:-off}).${RS}"
            echo -e "  ${DM}Это не поломка — Cloudflare не входит в список обхода.${RS}"
            echo -e "  ${DM}О работе обхода судите по строке «Доступно через туннель» выше.${RS}"
        fi
    fi
    echo ""
    pause
}

function SwitchProfile {
    local t="$1"
    local f="$CONF/warp_${t}.yaml"
    if ! is_filled "$f"; then
        echo -e "  ${RD}[ОШИБКА] Профиль №$t пуст — введите ключи (11/22/33/44/55)${RS}"
        sleep 2; return
    fi
    if [ "$(active_slot)" = "$t" ]; then
        echo -e "  ${YL}[ВНИМАНИЕ] Профиль №$t уже активен — переключение не требуется${RS}"
        sleep 2; return
    fi
    local prev=$(active_slot)
    touch "$TEST_LOCK"
    ln -sfn "$f" "$LINK"
    start_progress "Переключаюсь на Профиль №$t — жду подъём службы и проверяю связь"
    restart_q
    sleep 8
    local alive=1
    if [ -n "$(domains_list)" ] && ! profile_alive; then alive=0; fi
    save_slot_status "$t" "$alive"
    stop_progress
    if [ "$alive" = "1" ]; then
        resume_autoswitch
        echo -e "  ${GR}[Готово] Активен Профиль №$t — проверка пройдена, служба перезапущена${RS}"
    else
        echo ""
        echo -e "  ${RD}[ВНИМАНИЕ] Профиль №$t не работает — сайты через туннель не открываются${RS}"
        local ans
        read -rp "  ${BW}ОСТАТЬСЯ на Профиле №$t (S) или ВЕРНУТЬСЯ на прежний (Enter)?${RS} " ans
        ans=$(RU2EN "$ans")
        if [ "$ans" = "s" ]; then
            pause_autoswitch
            echo -e "  ${YL}[Готово] Остались на Профиле №$t — автоподбор на паузе${RS}"
        else
            ln -sfn "$CONF/warp_${prev}.yaml" "$LINK"
            restart_q
            echo -e "  ${GR}[Готово] Вернулись на Профиль №$prev${RS}"
        fi
    fi
    rm -f "$TEST_LOCK"
    sleep 2
}

# --- Адрес генератора WARP: settings.env с GitHub -> кеш на диске -> дефолт ---
function load_settings {
    local fetched
    fetched=$(curl -4 -fsS --connect-timeout 4 --max-time 8 "$REPO_SETTINGS" 2>/dev/null)
    if printf '%s' "$fetched" | grep -qE '^WARP_GENERATOR_URL="https?://[^"]+"[[:space:]]*$'; then
        printf '%s\n' "$fetched" > "$SETTINGS_LOCAL" 2>/dev/null
    fi
    if [ -s "$SETTINGS_LOCAL" ]; then
        source "$SETTINGS_LOCAL" 2>/dev/null
    fi
}

function InputKeysSlot {
    local f="$1" num="$3" tmp first cmd j
    load_settings
    while true; do
        clear
        FrameTitle " Профиль №$num — ВВОД КОНФИГУРАЦИИ "
        echo ""
        echo -e "  Перейдите на страницу ${CY}${WARP_GENERATOR_URL}${RS}"
        echo -e "  Найдите раздел ${GR}Clash${RS} и под ним нажмите на кнопку ${GR}AWG 2.0${RS}."
        echo -e "  Скопируйте весь текст со страницы и вставьте сюда одним куском."
        echo ""
        echo -e "  ${GR}[ Завершите ввод нажатием ${YL}Ctrl + D${RS}${GR} ]${RS}"
        echo ""
        echo -e "  ${DM}Скрипт сам вырежет нужный блок и очистит экран от лишнего текста.${RS}"
        echo ""
        echo -e "  ${YL}Enter${RS} — пропустить этот шаг."
        echo -e "  ${RD}D / Delete / Clear${RS} — очистить профиль (удалить ключи с диска)."
        echo ""
        tmp=$(mktemp)
        local first=""
        if read -r first; then
            first=$(printf '%s' "$first" | tr -d '\r\t ')
            if [ -z "$first" ]; then
                rm -f "$tmp"
                echo -e "  ${YL}[Шаг пропущен — ключи не изменены]${RS}"
                sleep 2
                return 1
            fi
            cmd=$(printf '%s' "$first" | tr '[:upper:]' '[:lower:]')
            if [ "$cmd" = "d" ] || [ "$cmd" = "delete" ] || [ "$cmd" = "clear" ]; then
                rm -f "$tmp"
                rm -f "$f"
                clear_slot_status "$num"
                if [ "$(active_slot)" = "$num" ]; then
                    for j in 1 2 3 4 5; do
                        if [ "$j" != "$num" ] && [ -s "$CONF/warp_${j}.yaml" ] && ! grep -q "EMPTY-SLOT" "$CONF/warp_${j}.yaml" 2>/dev/null; then ln -sfn "$CONF/warp_${j}.yaml" "$LINK"; break; fi
                    done
                    if [ ! -e "$LINK" ]; then
                        empty_slot_content 1 > "$SLOT1"
                        ln -sfn "$SLOT1" "$LINK"
                    fi
                    restart_q
                    echo -e "  ${GR}[Готово] Профиль №$num удален с диска, активирован доступный профиль${RS}"
                else
                    echo -e "  ${GR}[Готово] Профиль №$num удален с диска${RS}"
                fi
                sleep 2
                return 1
            fi
            printf '%s\n' "$first" > "$tmp"
            cat >> "$tmp" 2>/dev/null
        fi
        if ! grep -q '[^[:space:]]' "$tmp" 2>/dev/null; then
            rm -f "$tmp"
            echo -e "  ${YL}[Шаг пропущен — ключи не изменены]${RS}"
            sleep 2
            return 1
        fi
        tr -d '\r' < "$tmp" > "$tmp.clean"
        if ! grep -q '^proxies:' "$tmp.clean"; then
            rm -f "$tmp" "$tmp.clean" "$tmp.out"
            echo -e "  ${RD}[ОШИБКА] Блок proxies: не найден — конфигурация НЕ сохранена${RS}"
            echo -e "  ${RD}Похоже, вы скопировали раздел AWG 2.0 — нужен текст под кнопкой Clash${RS}"
            sleep 4
            continue
        fi
        awk '
            BEGIN { started=0; inanch=0; n=0; bad=0 }
            {
                line=$0
                if (inanch) {
                    if (line ~ /^[ \t]+[^ \t]/) { s=line; sub(/^[ \t]+/, "", s); anchor[n++]=s; next }
                    inanch=0
                }
                if (!started && line ~ /^[A-Za-z_][A-Za-z0-9_-]*:[ \t]*&[A-Za-z0-9_-]+[ \t]*$/) { inanch=1; next }
                if (!started && line ~ /^proxies:/) { started=1; print line; next }
                if (started) {
                    if (line ~ /^(proxy-groups|rules):/) exit
                    if (line ~ /^[ \t]*<<:[ \t]*\*[A-Za-z0-9_-]+/) {
                        if (n == 0) bad=1
                        ind = substr(line, 1, index(line, "<<") - 1)
                        for (k=0; k<n; k++) print ind anchor[k]
                    } else print line
                }
            }
            END { if (bad || !started) exit 9 }
        ' "$tmp.clean" > "$tmp.out" 2>/dev/null
        if [ $? -ne 0 ] || [ "$(grep -cE '^[[:space:]]*-[[:space:]]*name:' "$tmp.out")" -lt 1 ] \
           || [ "$(grep -c 'private-key:' "$tmp.out")" -lt 1 ]; then
            rm -f "$tmp" "$tmp.clean" "$tmp.out"
            echo -e "  ${RD}[ОШИБКА] Ключи не распознаны (нет блока warp-common или private-key).${RS}"
            echo -e "  ${RD}Вставьте текст целиком под кнопкой Clash и повторите${RS}"
            sleep 4
            continue
        fi
        NPROXY=$(grep -cE '^[[:space:]]*-[[:space:]]*name:' "$tmp.out")
        tee "$f" < "$tmp.out" > /dev/null
        chmod 600 "$f" 2>/dev/null
        rm -f "$tmp" "$tmp.clean" "$tmp.out"
        clear
        echo -e "  ${GR}[Готово] Ключи сохранены в Профиль №$num (прокси: $NPROXY)${RS}"
        clear_slot_status "$num"
        resume_autoswitch
        echo -e "  ${DM}Файл профиля: $f${RS}"
        sleep 2
        return 0
    done
}


function ClearAll {
    local yn i
    echo -n "Точно удалить ключи из ВСЕХ ПЯТИ профилей? (y/n): "
    read yn; yn=$(RU2EN "$yn")
    if [ "$yn" != "y" ]; then echo -e "  ${DM}Отменено${RS}"; sleep 1; return; fi
    for i in 1 2 3 4 5; do rm -f "$CONF/warp_${i}.yaml"; done
    rm -f "$SLOT_STATUS_FILE"
    rm -f "$SLOT_STATUS_TIME"
    empty_slot_content 1 > "$SLOT1"
    ln -sfn "$SLOT1" "$LINK"
    restart_q
    resume_autoswitch
    echo -e "  ${GR}[Готово] Все профили удалены с диска, активен Профиль №1${RS}"
    sleep 2
}


function CheckAllProfiles {
    local i prev=$(active_slot) ok=0 filled=0 res dfill
    dfill=$(printf '%.0s.' $(seq 1 18))
    touch "$TEST_LOCK"
    echo ""
    echo -e "  ${BW}Проверка всех профилей — тест каждого через туннель${RS}"
    echo -e "  ${DM}Может занять до минуты; исходный профиль будет возвращён${RS}"
    echo ""
    for i in 1 2 3 4 5; do
        if ! is_filled "$CONF/warp_${i}.yaml"; then
            echo -e "  Профиль №$i ${dfill} ${GY}[ ПУСТ — пропущен ]${RS}"
            clear_slot_status "$i"
            continue
        fi
        filled=$((filled+1))
        start_progress "  Профиль №$i ${dfill} ${YL}проверяю${RS}"
        if [ "$i" != "$prev" ]; then
            ln -sfn "$CONF/warp_${i}.yaml" "$LINK"
            restart_q
            sleep 6
        fi
        if [ -n "$(domains_list)" ] && profile_alive; then res=1; else res=0; fi
        save_slot_status "$i" "$res"
        stop_progress
        if [ "$res" = "1" ]; then
            echo -e "  Профиль №$i ${dfill} ${GR}[ РАБОТАЕТ ]${RS}"; ok=$((ok+1))
        else
            echo -e "  Профиль №$i ${dfill} ${RD}[ НЕ РАБОТАЕТ ]${RS}"
        fi
    done
    ln -sfn "$CONF/warp_${prev}.yaml" "$LINK"
    restart_q
    echo ""
    echo ""
    echo -e "  ${BW}Итог:${RS} рабочих из заполненных — ${GR}$ok из $filled${RS}."
    echo -e "  Активен Профиль №$prev (как до проверки)."
    rm -f "$TEST_LOCK"
    pause
}

function ProfilesMenu {
    while true; do
        clear
        FrameTitle " ПРОФИЛИ WARP "
        local a=$(active_slot) i pt sp pad st col
        echo ""
        local ltime=$(cat "$SLOT_STATUS_TIME" 2>/dev/null)
        local lnote=""
        if [ -n "$ltime" ]; then
            lnote="   (Последняя общая проверка: $ltime)"
        elif [ -s "$SLOT_STATUS_FILE" ]; then
            lnote="   (Последняя общая проверка: давно)"
        fi
        echo -e "  ${BW}Сейчас активен:${RS} ${GR}Профиль №$a${RS}${DM}${lnote}${RS}"
        echo ""
        local sst dot
        for i in 1 2 3 4 5; do
            if [ "$i" = "$a" ]; then
                col="${GY}(${GR}$i${GY})${RS} ${GR}Выбран профиль №$i${RS}"
                pt="Выбран профиль №$i"
                st="${GR}[ АКТИВЕН ]${RS}"; stt="[ АКТИВЕН ]"
            elif is_filled "$CONF/warp_${i}.yaml"; then
                col="${GY}(${BW}$i${GY})${RS} ${WT}Выбрать профиль №$i${RS}"
                pt="Выбрать профиль №$i"
                st="${GR}[ ГОТОВ ]${RS}"; stt="[ ГОТОВ ]"
            else
                col="${GY}(${BW}$i${GY})${RS} ${WT}Выбрать профиль №$i${RS}"
                pt="Выбрать профиль №$i"
                st="${RD}[ ПУСТ ]${RS}"; stt="[ ПУСТ ]"
            fi
            if ! is_filled "$CONF/warp_${i}.yaml"; then
                dot="${DM}○${RS}"
            elif [ "$(get_slot_status "$i")" = "1" ]; then
                dot="${GR}●${RS}"
            elif [ "$(get_slot_status "$i")" = "0" ]; then
                dot="${RD}●${RS}"
            else
                dot="${GY}○${RS}"
            fi
            pad=$(( 44 - 6 - $(charlen "$pt") - $(charlen "$stt") )); [ "$pad" -lt 1 ] && pad=1
            sp=$(printf '%*s' "$pad" '')
            echo -e "  ${dot} ${col}${sp}${st}  ${GY}|${RS}  ${GY}(${YL}$i$i${GY})${RS} ${YL}Изменить${RS} / ${RD}Удалить${RS}"
        done
        echo ""
        echo -e "           ${DM}┌────────────── Обозначение статусов ──────────────┐${RS}"
        echo -e "           ${DM}│${RS}  ${GR}●${RS} работал   ${RD}●${RS} не работал   ${GY}○${RS} ещё не проверялся  ${DM}│${RS}"
        echo -e "           ${DM}└──────────────────────────────────────────────────┘${RS}"
        echo ""
        echo -e "  ${GY}(${BW}6${GY})${RS} ${WT}Проверить все профили${RS} ${GY}(какой живой)${RS}"
        echo -e "  ${GY}(${BW}0${GY})${RS} ${WT}Назад${RS} ${GY}(или Enter)${RS}"
        echo -e "                              ${GY}(${RD}C${GY})${RS} ${RD}Удалить ключи для всех профилей${RS}"
        echo ""
        local c; c=$(get_act)
        case "$c" in
            1) SwitchProfile 1 ;;
            2) SwitchProfile 2 ;;
            3) SwitchProfile 3 ;;
            4) SwitchProfile 4 ;;
            5) SwitchProfile 5 ;;
            6) CheckAllProfiles ;;
            11) InputKeysSlot "$SLOT1" "Профиль №1" 1 && restart_q ;;
            22) InputKeysSlot "$SLOT2" "Профиль №2" 2 && restart_q ;;
            33) InputKeysSlot "$SLOT3" "Профиль №3" 3 && restart_q ;;
            44) InputKeysSlot "$SLOT4" "Профиль №4" 4 && restart_q ;;
            55) InputKeysSlot "$SLOT5" "Профиль №5" 5 && restart_q ;;
            c|C) ClearAll ;;
            0|"") return ;;
            *) echo -e "  ${RD}[ОШИБКА] Неверный ввод — повторите${RS}"; sleep 1 ;;
        esac
    done
}


function ToggleMode {
    local m new
    m=$(grep "^mode:" "$CFGS" 2>/dev/null | awk '{print $2}')
    if [ "$m" = "global" ]; then new="rule"; else new="global"; fi
    sed -i "s/^mode: .*/mode: $new/" "$CFGS"
    restart_q
    if [ "$new" = "global" ]; then
        echo -e "  ${GR}[Готово] Режим изменен: Глобальный — весь трафик через VPN${RS}"
    else
        echo -e "  ${GR}[Готово] Режим изменен: Обход по списку сайтов${RS}"
    fi
    sleep 2
}

function ToggleService {
    if svc_on; then
        systemctl stop mihomo
        echo -e "  ${YL}[Готово] Туннель остановлен${RS}"
    else
        systemctl start mihomo
        echo -e "  ${GR}[Готово] Туннель запущен${RS}"
    fi
    sleep 2
}

function ToggleAutostart {
    if auto_on; then
        systemctl disable mihomo > /dev/null 2>&1
        echo -e "  ${YL}[Готово] Автозапуск отключен${RS}"
    else
        systemctl enable mihomo > /dev/null 2>&1
        echo -e "  ${GR}[Готово] Автозапуск включен${RS}"
    fi
    sleep 2
}

function ToggleSSH {
    if [ -f "$INFORMER" ]; then
        rm -f "$INFORMER"
        echo -e "  ${YL}[Готово] Информер SSH удален${RS}"
    else
        install_informer
        echo -e "  ${GR}[Готово] Информер SSH установлен${RS}"
    fi
    sleep 2
}
function SettingsMenu {
    while true; do
        clear
        FrameTitle " НАСТРОЙКИ СЛУЖБЫ "
        echo ""
        local st_txt st_col au_txt au_col ssh_txt ssh_col
        if svc_on; then st_txt="Работает"; st_col=$GR; else st_txt="Остановлен"; st_col=$YL; fi
        if auto_on; then au_txt="Включен"; au_col=$GR; else au_txt="Выключен"; au_col=$YL; fi
        if [ -f "$INFORMER" ]; then ssh_txt="Включено"; ssh_col=$GR; else ssh_txt="Выключено"; ssh_col=$YL; fi
        menu_item 1 "Туннель службы (Сам обход через VPN)" "${st_col}[ ${st_txt} ]${RS}"
        menu_item 2 "Автозапуск Mihomo при загрузке" "${au_col}[ ${au_txt} ]${RS}"
        menu_item 3 "Состояние Mihomo при входе по SSH" "${ssh_col}[ ${ssh_txt} ]${RS}"
        echo ""
        echo -e "  ${GY}Нажмите номер — состояние переключится сразу.${RS}"
        echo ""
        echo -e "  ${GY}(${BW}0${GY})${RS} ${WT}Назад${RS} ${GY}(или Enter)${RS}"
        echo ""
        local c; c=$(get_act)
        case "$c" in
            1) ToggleService ;;
            2) ToggleAutostart ;;
            3) ToggleSSH ;;
            0|"") return ;;
            *) echo -e "  ${RD}[ОШИБКА] Неверный ввод — повторите${RS}"; sleep 1 ;;
        esac
    done
}

function LogsScreen {
    clear
    FrameTitle " ЖИВЫЕ ЛОГИ ЯДРА MIHOMO "
    echo ""
    echo -e "  ${DM}Выход из просмотра: Ctrl + C${RS}"
    echo ""
    stty -echoctl
    journalctl -u mihomo.service -f --no-pager
    stty echoctl
    printf '\n\033[36m──────────────────────────────────────────────────\033[0m\n'
    pause
}

function ApplyUtilUpdate {
    local sha="$1" tmp nc _r
    nc=$(date +%s)
    tmp=$(mktemp)
    env -i curl -sL -H "Cache-Control: no-cache" --connect-timeout 15 -o "$tmp" "${REPO_UTIL}?nc=${nc}" 2>/dev/null
    if [ -s "$tmp" ] && bash -n "$tmp" 2>/dev/null; then
        cp -f "$tmp" "$UTIL_FILE.new"
        mv -f "$UTIL_FILE.new" "$UTIL_FILE"
        chmod 755 "$UTIL_FILE" 2>/dev/null
        if [ -n "$sha" ]; then printf '%s\n' "$sha" > "$CONF/.util_commit"; fi
        echo -e "        ${GR}[Готово] Панель обновлена${RS}"
        rm -f "$tmp"
        echo ""
        echo -n "Нажмите Enter — панель запустится заново... "
        read _r
        kill "$WD_PID" 2>/dev/null
        exec "$UTIL_FILE"
    else
        echo -e "        ${RD}[ОШИБКА] Файл на GitHub поврежден — обновление отменено${RS}"
    fi
    rm -f "$tmp"
}


function RunUpdateCore {
    clear
    FrameTitle " ПРОВЕРКА ОБНОВЛЕНИЙ С GITHUB "
    echo ""
    echo -en "  ${DM}# #${RS} Проверка обновлений утилиты mihomoutil на GitHub... "
    local nc=$(date +%s)
    local util_sha=$(env -i curl -s -H "Cache-Control: no-cache" --connect-timeout 10 "${REPO_API}&nc=${nc}" 2>/dev/null | grep '"sha"' | head -n1 | cut -d'"' -f4)
    local util_mark=$(cat "$CONF/.util_commit" 2>/dev/null)
    if [ -n "$util_sha" ]; then
        echo -e "${GR}[Готово]${RS}"
        if [ -n "$util_mark" ] && [ "$util_sha" = "$util_mark" ]; then
            echo -e "        ${DM}Обновлений не обнаружено — у вас последняя версия${RS}"
        elif [ -n "$util_mark" ]; then
            echo -e "        ${YL}Доступна новая версия панели — устанавливаю...${RS}"
            ApplyUtilUpdate "$util_sha"
        else
            local tmp0
            tmp0=$(mktemp)
            env -i curl -sL -H "Cache-Control: no-cache" --connect-timeout 15 -o "$tmp0" "${REPO_UTIL}?nc=${nc}" 2>/dev/null
            if [ -s "$tmp0" ] && bash -n "$tmp0" 2>/dev/null && diff -q "$tmp0" "$UTIL_FILE" > /dev/null 2>&1; then
                printf '%s\n' "$util_sha" > "$CONF/.util_commit"
                rm -f "$tmp0"
                echo -e "        ${DM}Обновлений не обнаружено — у вас последняя версия${RS}"
            elif [ -s "$tmp0" ] && bash -n "$tmp0" 2>/dev/null; then
                rm -f "$tmp0"
                local yn
                echo ""
                echo -e "        ${YL}На GitHub найден другой файл панели.${RS}"
                echo -n "        Установить версию с GitHub? (y/n): "
                read yn; yn=$(RU2EN "$yn")
                if [ "$yn" = "y" ]; then
                    echo -e "        ${YL}Устанавливаю...${RS}"
                    ApplyUtilUpdate "$util_sha"
                else
                    echo -e "        ${DM}Отменено — сначала залейте свою версию в репозиторий${RS}"
                fi
            else
                rm -f "$tmp0"
                echo -e "        ${RD}[ОШИБКА] Файл на GitHub поврежден — обновление отменено${RS}"
            fi
        fi
    else
        echo -e "${YL}[API недоступен]${RS}"
        echo -e "        ${DM}Резервная проверка по содержимому файла...${RS}"
        local tmp1
        tmp1=$(mktemp)
        env -i curl -sL -H "Cache-Control: no-cache" --connect-timeout 15 -o "$tmp1" "${REPO_UTIL}?nc=${nc}" 2>/dev/null
        if [ -z "$(cat "$tmp1" 2>/dev/null)" ]; then
            echo -e "        ${RD}GitHub недоступен — проверьте интернет и повторите позже${RS}"
        elif bash -n "$tmp1" 2>/dev/null && diff -q "$tmp1" "$UTIL_FILE" > /dev/null 2>&1; then
            echo -e "        ${DM}Обновлений не обнаружено — у вас последняя версия${RS}"
        elif bash -n "$tmp1" 2>/dev/null; then
            echo -e "        ${YL}Доступна новая версия панели — устанавливаю...${RS}"
            ApplyUtilUpdate ""
        else
            echo -e "        ${RD}[ОШИБКА] Файл на GitHub поврежден — обновление отменено${RS}"
        fi
        rm -f "$tmp1"
    fi
    echo ""
    pause
}

GEO_CACHE=/tmp/mihomo_geo_ru.txt
GEO_BG_FILE=/tmp/mihomo_geo_bg.txt
# Гео-данные за сессию: собираются один раз при первом рисовании меню,
# дальше меню рисуется мгновенно — без сети и без значка ожидания.
# Если первая проверка не удалась — тихая фоновая повторная проверка,
# результат подхватывается при следующей перерисовке меню
GEO_SESSION=""
GEO_BG_PID=""
GEO_LAST_TRY=0

# --- Внешний IP с кэшем на 10 минут, чтобы перерисовка меню не тормозила ---
function get_geo_line {
    local line
    if [ -f "$GEO_CACHE" ]; then
        local age=$(( $(date +%s) - $(stat -c %Y "$GEO_CACHE" 2>/dev/null || echo 0) ))
        if [ "$age" -lt 600 ]; then
            line=$(cat "$GEO_CACHE" 2>/dev/null)
            if [ -n "$line" ]; then printf '%s' "$line"; return; fi
        fi
    fi
    local resp ip country isp
    resp=$(curl -4 -s --connect-timeout 3 --max-time 6 "http://ip-api.com/json/?fields=query,country,isp&lang=ru")
    ip=$(printf '%s' "$resp" | grep -o '"query":"[^"]*"' | cut -d'"' -f4)
    country=$(printf '%s' "$resp" | grep -o '"country":"[^"]*"' | cut -d'"' -f4)
    isp=$(printf '%s' "$resp" | grep -o '"isp":"[^"]*"' | cut -d'"' -f4)
    # Резерв 1: api.myip.com (IP + страна)
    if [ -z "$ip" ]; then
        resp=$(curl -4 -s --connect-timeout 2 --max-time 5 "https://api.myip.com" 2>/dev/null)
        ip=$(printf '%s' "$resp" | grep -o '"ip":"[^"]*"' | cut -d'"' -f4)
        country=$(printf '%s' "$resp" | grep -o '"country":"[^"]*"' | cut -d'"' -f4)
        isp=""
    fi
    # Резерв 2: ifconfig.me (только IP)
    if [ -z "$ip" ]; then
        ip=$(curl -4 -s --connect-timeout 2 --max-time 5 "https://ifconfig.me/ip" 2>/dev/null | tr -d '[:space:]')
        printf '%s' "$ip" | grep -qE '^[0-9]+(\.[0-9]+){3}$' || ip=""
        country=""; isp=""
    fi
    if [ -n "$ip" ]; then
        if [ -n "$isp" ]; then
            line=$(printf '%s\t%s, %s' "$ip" "$country" "$isp")
        elif [ -n "$country" ]; then
            line=$(printf '%s\t%s' "$ip" "$country")
        else
            line=$(printf '%s\t' "$ip")
        fi
        printf '%s' "$line" > "$GEO_CACHE" 2>/dev/null
    else
        line=$(printf '%s\t-' "Не определено")
    fi
    printf '%s' "$line"
}

function menu_item {
    local n="$1" t="$2" s="$3"
    if [ -z "$s" ]; then
        echo -e "  ${GY}(${BW}${n}${GY})${RS} ${WT}${t}${RS}"
        return
    fi
    local pad=$(( 57 - 7 - $(charlen "$t") )); [ "$pad" -lt 1 ] && pad=1
    local sp=$(printf '%*s' "$pad" '')
    echo -e "  ${GY}(${BW}${n}${GY})${RS} ${WT}${t}${RS}${sp}${s}"
}

function Menu {
    clear
    FrameTitle " ПАНЕЛЬ УПРАВЛЕНИЯ И АВТОМАТИЗАЦИИ MIHOMOUTIL "
    echo ""
    local mode_str=$(grep "^mode:" "$CFGS" 2>/dev/null | awk '{print $2}')
    local prof=$(active_slot)
    local err_count=$(cat "$ERR_COUNT_FILE" 2>/dev/null || echo "0")
    local last_err=$(cat "$LAST_ERR_FILE" 2>/dev/null || echo "Ошибок нет")
    local n_dom=$(domains_list | grep -c .)
    local geo geo_ip geo_info
    # Подхватить результат фоновой проверки, если он уже пришёл
    if [ -f "$GEO_BG_FILE" ]; then
        local bgv=$(cat "$GEO_BG_FILE" 2>/dev/null)
        if [ -n "$bgv" ] && [ "$(printf '%s' "$bgv" | cut -f1)" != "Не определено" ]; then
            GEO_SESSION="$bgv"
        fi
        rm -f "$GEO_BG_FILE" 2>/dev/null
    fi
    if [ -z "$GEO_SESSION" ]; then
        local spin_msg="  ${DM}Проверка соединения и сбор данных...${RS}"
        ( while :; do for s in '⠋' '⠙' '⠹' '⠸' '⠼' '⠴' '⠦' '⠧' '⠇' '⠏'; do printf '\r%s %s' "$spin_msg" "$s"; sleep 0.12; done; done ) & SPIN_GEO_PID=$!
        GEO_SESSION=$(get_geo_line)
        kill "$SPIN_GEO_PID" 2>/dev/null; wait "$SPIN_GEO_PID" 2>/dev/null
        printf '\r\033[K'
    elif [ "$(printf '%s' "$GEO_SESSION" | cut -f1)" = "Не определено" ] \
         && { [ -z "$GEO_BG_PID" ] || ! kill -0 "$GEO_BG_PID" 2>/dev/null; } \
         && [ $(( $(date +%s) - GEO_LAST_TRY )) -ge 60 ]; then
        # Первый запрос не удался: тихая фоновая проверка, не чаще раза в минуту
        GEO_LAST_TRY=$(date +%s)
        ( sleep 1; get_geo_line > "$GEO_BG_FILE" 2>/dev/null ) & GEO_BG_PID=$!
    fi
    geo="$GEO_SESSION"

    geo_ip=$(printf '%s' "$geo" | cut -f1)
    geo_info=$(printf '%s' "$geo" | cut -f2)
    local ssh_txt ssh_col
    if [ -f "$INFORMER" ]; then ssh_txt="Вкл"; ssh_col=$GR; else ssh_txt="Выкл"; ssh_col=$YL; fi

    local st_txt st_col au_txt au_col mode_txt mode_col
    if svc_on; then st_txt="Запущен"; st_col=$GR; else st_txt="Остановлен"; st_col=$RD; fi
    if auto_on; then au_txt="Вкл"; au_col=$GR; else au_txt="Выкл"; au_col=$YL; fi
    if [ "$mode_str" = "global" ]; then
        mode_txt="Глобальный режим"; mode_col=$YL
    else
        mode_txt="По списку сайтов"; mode_col=$CY
    fi

    local div fill
    div=$(printf '%.0s─' $(seq 1 78))
    echo -e " ${GY}${div}${RS}"
    echo -e "  ${WT}Статус Mihomo: ${st_col}${st_txt}${RS} ${GY}|${RS} ${WT}Автозапуск: ${au_col}${au_txt}${RS} ${GY}|${RS} ${WT}Инфо-строка по SSH: ${ssh_col}${ssh_txt}${RS}"
    echo -e " ${GY}${div}${RS}"
    echo ""
    if [ "$geo_info" = "-" ]; then
        echo -e "  ${WT}Внешний IP: ${YL}Не определено${RS} ${GY}(обновится автоматически)${RS}"
    elif [ -n "$geo_info" ]; then
        echo -e "  ${BW}Внешний IP: ${YL}${geo_ip}${RS} ${GY}(${geo_info})${RS}"
    else
        echo -e "  ${BW}Внешний IP: ${YL}${geo_ip}${RS}"
    fi
    local n_live=0 dead_str="" dtmp dcnt=0
    while IFS= read -r dtmp; do
        [ -z "$dtmp" ] && continue
        if is_dead "$dtmp"; then
            dead_str="${dead_str:+$dead_str, }$dtmp"; dcnt=$((dcnt+1))
        else
            n_live=$((n_live+1))
        fi
    done < <(domains_list)
    if [ "$err_count" -gt 0 ] && [ "$n_live" -gt 0 ] && [ "$err_count" -gt $(( n_live / 2 )) ]; then
        echo -e "  ${BW}VPN-туннель: ${RD}ПРОБЛЕМЫ${RS} ${GY}(сбоев: ${err_count} из ${n_live})${RS}"
    elif [ "$err_count" -gt 1 ]; then
        echo -e "  ${BW}VPN-туннель: ${GR}РАБОТАЕТ${RS} ${GY}(недоступны: ${err_count} из ${n_live})${RS}"
    elif [ "$err_count" -eq 1 ]; then
        echo -e "  ${BW}VPN-туннель: ${GR}РАБОТАЕТ${RS} ${GY}(недоступен: ${last_err:0:30})${RS}"
    else
        echo -e "  ${BW}VPN-туннель: ${GR}РАБОТАЕТ${RS} ${GY}(сбоев: 0)${RS}"
    fi
    if [ "$err_count" -gt 0 ]; then
        if [ -f "$AUTO_PAUSE" ]; then
            echo -e "              ${YL}Автоподбор профиля на паузе — выберите профиль вручную (пункт 5)${RS}"
        elif [ "$n_live" -gt 0 ] && [ "$err_count" -eq "$n_live" ]; then
            echo -e "              ${YL}Не открывается ни один сайт — устарели ключи WARP (пункт 5)${RS}"
        else
            echo -e "              ${YL}Для повторной проверки нажмите клавишу T${RS}"
        fi
    fi
    if [ "$dcnt" -gt 0 ]; then
        local dshow="$dead_str"
        [ "$dcnt" -gt 2 ] && dshow="$(printf '%s' "$dead_str" | cut -d, -f1-2) +$((dcnt-2))"
        echo -e "              ${DM}Мёртвые: ${dshow} (в сбои не входят)${RS}"
    fi
    echo ""

    # Секции: плашка ■ на белом фоне + подчёркивание до 79-й колонки
    local sec1=" ■ МАРШРУТИЗАЦИЯ И ОБХОД БЛОКИРОВОК "
    local sec2=" ■ УПРАВЛЕНИЕ ТРАФИКОМ И СИСТЕМОЙ "
    fill=$(printf '%*s' $(( 79 - 2 - $(charlen "$sec1") )) '' | tr ' ' '_')
    echo -e "  ${HDR}${sec1}${RS}${BW}${fill}${RS}"

    # Пункты: значения прижаты к 57-й колонке, как в образце
    local pad
    local d1="Список сайтов в обходе"
    local v1
    if [ "$n_dom" -gt 0 ]; then v1="[ ${CY}Доменов: ${n_dom}${RS} ${WT}]"; else v1="[ ${RD}список пуст${RS} ${WT}]"; fi
    pad=$(( 57 - 7 - $(charlen "$d1") )); [ "$pad" -lt 1 ] && pad=1
    echo -e "  ${GY}(${BW}1${GY})${RS} ${WT}${d1}${RS}$(printf '%*s' "$pad" '')${WT}${v1}${RS}"
    echo -e "  ${GY}(${BW}2${GY})${RS} ${WT}Добавить один домен${RS}"
    echo -e "  ${GY}(${BW}3${GY})${RS} ${WT}Добавить домены списком${RS}"
    echo -e "  ${GY}(${BW}4${GY})${RS} ${WT}Удалить домены${RS}"
    echo ""
    fill=$(printf '%*s' $(( 79 - 2 - $(charlen "$sec2") )) '' | tr ' ' '_')
    echo -e "  ${HDR}${sec2}${RS}${BW}${fill}${RS}"
    local d5="Профили с конфигурациями WARP"
    pad=$(( 57 - 7 - $(charlen "$d5") )); [ "$pad" -lt 1 ] && pad=1
    echo -e "  ${GY}(${BW}5${GY})${RS} ${WT}${d5}${RS}$(printf '%*s' "$pad" '')${WT}[ ${CY}Выбран: №${prof}${RS} ${WT}]${RS}"
    local dead_list="" di dw
    for di in 1 2 3 4 5; do
        is_filled "$CONF/warp_${di}.yaml" || continue
        [ "$(get_slot_status "$di")" = "0" ] && dead_list="${dead_list:+$dead_list, }№$di"
    done
    if [ -n "$dead_list" ]; then
        if echo "$dead_list" | grep -q ','; then dw="Не работают профили:"; else dw="Не работает профиль:"; fi
        echo -e "       ${RD}${dw} ${dead_list} — проверьте вручную (пункт 5)${RS}"
    fi
    local d6="Режим обхода"
    pad=$(( 57 - 7 - $(charlen "$d6") )); [ "$pad" -lt 1 ] && pad=1
    echo -e "  ${GY}(${BW}6${GY})${RS} ${WT}${d6}${RS}$(printf '%*s' "$pad" '')${WT}[ ${mode_col}${mode_txt}${RS} ${WT}]${RS}"
    echo -e "  ${GY}(${BW}7${GY})${RS} ${WT}Настройки (туннель, автозапуск, SSH-информер)${RS}"
    echo ""
    echo -e " ${GY}${div}${RS}"
    # Нижние клавиши: промежутки считаются из ширин строк, а не набиты руками
    local k1="${GY}[${BW}T${GY}]${WT}-${GR}Проверка обхода${RS}"
    local k2="${GY}[${BW}L${GY}]${WT}-Логи${RS}"
    local k3="${GY}[${BW}U${GY}]${WT}-Обновление${RS}"
    local k4="${GY}[${BW}H${GY}]${WT}-Справка${RS}"
    local n1=$(charlen "[T]-Проверка обхода")
    local n2=$(charlen "[L]-Логи")
    local n3=$(charlen "[U]-Обновление")
    local n4=$(charlen "[H]-Справка")
    local tot=$(( n1 + n2 + n3 + n4 ))
    local gap=$(( (78 - tot) / 3 )); [ "$gap" -lt 1 ] && gap=1
    local rem=$(( 78 - tot - gap * 3 ))
    local g1=$gap g3=$gap
    [ "$rem" -ge 1 ] && g1=$(( g1 + 1 ))
    [ "$rem" -ge 2 ] && g3=$(( g3 + 1 ))
    echo -e " ${k1}$(printf '%*s' "$g1" '')${k2}$(printf '%*s' "$gap" '')${k3}$(printf '%*s' "$g3" '')${k4}"
    local ex="${GY}[${BW}E${GY}]${WT},${GY}[${BW}Enter${GY}]${WT}-${RD}Выход${RS}"
    local exlen=$(charlen "[E], [Enter]-Выход")
    echo -e " $(printf '%*s' $(( 78 - exlen )) '')${ex}"
    echo -e " ${GY}${div}${RS}"
    echo ""
}


if [ "$#" -gt 0 ]; then
    case "$1" in
        -h|--help) ShowHelp; exit 0 ;;
        --list)
            if [ -f "$RULES" ]; then
                domains_list
                [ -z "$(domains_list)" ] && echo "Список пуст."
            else echo "Список пуст."; fi
            exit 0 ;;
        --add)
            if [ -z "$2" ]; then echo "Укажите домен!"; exit 1; fi
            new_d=$(echo "$2" | tr -d ' ')
            if [ ! -f "$RULES" ]; then echo "payload:" > "$RULES"; fi
            if domains_list | grep -qx "$new_d"; then echo "Уже есть в списке."; exit 0; fi
            sed -i "/^payload:/a\\  - 'DOMAIN-SUFFIX,$new_d'" "$RULES"
            restart_q
            echo "Домен $new_d добавлен и применен."
            exit 0 ;;
        --remove)
            if [ -z "$2" ]; then echo "Укажите домен!"; exit 1; fi
            new_d=$(echo "$2" | tr -d ' ')
            if ! grep -qF "DOMAIN-SUFFIX,$new_d'" "$RULES"; then echo "Домена нет в списке."; exit 0; fi
            for _ln in $(grep -nF "DOMAIN-SUFFIX,$new_d'" "$RULES" | cut -d: -f1 | sort -rn); do sed -i "${_ln}d" "$RULES"; done
            restart_q
            echo "Домен $new_d удален и применен."
            exit 0 ;;
        --bulk) BulkEditMenu; exit 0 ;;
        --check) FullCheckMenu; exit 0 ;;
        --mode-selective)
            sed -i 's/^mode: .*/mode: rule/' "$CFGS"
            restart_q
            echo "Шлюз переведен в режим обхода по списку сайтов."
            exit 0 ;;
        --mode-global)
            sed -i 's/^mode: .*/mode: global/' "$CFGS"
            restart_q
            echo "Шлюз переведен в глобальный режим (Все через VPN)."
            exit 0 ;;
        --config-num1) SwitchProfile 1; exit 0 ;;
        --config-num2) SwitchProfile 2; exit 0 ;;
        --config-num3) SwitchProfile 3; exit 0 ;;
        --config-num4) SwitchProfile 4; exit 0 ;;
        --config-num5) SwitchProfile 5; exit 0 ;;
        --keys-1) InputKeysSlot "$SLOT1" "Профиль №1" 1 && restart_q; exit 0 ;;
        --keys-2) InputKeysSlot "$SLOT2" "Профиль №2" 2 && restart_q; exit 0 ;;
        --keys-3) InputKeysSlot "$SLOT3" "Профиль №3" 3 && restart_q; exit 0 ;;
        --keys-4) InputKeysSlot "$SLOT4" "Профиль №4" 4 && restart_q; exit 0 ;;
        --keys-5) InputKeysSlot "$SLOT5" "Профиль №5" 5 && restart_q; exit 0 ;;
        --start) systemctl start mihomo && echo "Служба запущена."; exit 0 ;;
        --stop) systemctl stop mihomo && echo "Служба остановлена."; exit 0 ;;
        --enable) systemctl enable mihomo > /dev/null 2>&1 && echo "Автозапуск включен."; exit 0 ;;
        --disable) systemctl disable mihomo > /dev/null 2>&1 && echo "Автозапуск отключен."; exit 0 ;;
        --ssh-enable) install_informer; echo "Информер SSH приветствия успешно внедрен."; exit 0 ;;
        --ssh-disable) rm -f "$INFORMER"; echo "Информер SSH приветствия полностью удален."; exit 0 ;;
        --update) RunUpdateCore; exit 0 ;;
        --logs) journalctl -u mihomo.service -f --no-pager; exit 0 ;;
        *) ShowHelp; exit 0 ;;
    esac
fi

BackgroundWatchdog & WD_PID=$!
trap 'kill "$WD_PID" 2>/dev/null' EXIT INT TERM

while true; do
    Menu
    c=$(get_act)
    case "$c" in
        1) FullCheckMenu ;;
        2) AddSiteMenu ;;
        3) BulkEditMenu ;;
        4) RemoveSiteMenu ;;
        5) ProfilesMenu ;;
        6) ToggleMode ;;
        7) SettingsMenu ;;
        t|T) VpnCheckMenu ;;
        h|H) HelpScreen ;;
        u|U) RunUpdateCore ;;
        l|L) LogsScreen ;;
        e|E|"") clear; exit 0 ;;
        *) echo -e "  ${RD}[ОШИБКА] Неверный ввод — повторите${RS}"; sleep 1 ;;
    esac
done
# === END_OF_UTIL ===
