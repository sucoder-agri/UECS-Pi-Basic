#!/bin/sh
# This script is to be used with UECS Pi Basic 
# cron will trigger this shellscript to send data
# to GAS (Google Apps script)
#
# 北海道静内農業高等学校 Hokkaido Shizunai Agricultural Highschool
# Created Apr 30th 2024
# Revised Feb 24th 2026
#
# 改修予定
# doPost() にする

########################################
# Target UECS device
########################################
Room="1"
Region="11"
Order="1"
Priority="1"
NodeType="cMC"
Node="0"

########################################
# Retry setting
########################################
max_retry=3
retry=0
valid_data=0

########################################
# CCM fetch
########################################
while [ $retry -lt $max_retry ]; do

    #echo "CCM取得試行: $((retry+1))回目"

    CCMvalue=$(timeout 20 netcat -u -l -k -p 16520)

    VALUES="InAirTemp InAirHumid InAirAbsHumid InAirDP InAirHD"

    for Variables in $VALUES; do
        RESULT=$(echo "$CCMvalue" | \
        grep -oP "<DATA type=\"$Variables\.$NodeType\" room=\"$Room\" region=\"$Region\" order=\"$Order\" priority=\"$Priority\"[^>]*>\K[^<]+" | \
        tail -1)

        case $Variables in
            "InAirTemp")     InAirTemp="$RESULT" ;;
            "InAirHumid")    InAirHumid="$RESULT" ;;
            "InAirAbsHumid") InAirAbsHumid="$RESULT" ;;
            "InAirDP")       InAirDP="$RESULT" ;;
            "InAirHD")       InAirHD="$RESULT" ;;
        esac
    done

    ########################################
    # check data
    ########################################
    if [ -z "$InAirTemp" ] || \
       [ -z "$InAirHumid" ] || \
       [ -z "$InAirAbsHumid" ] || \
       [ -z "$InAirDP" ] || \
       [ -z "$InAirHD" ]; then

        retry=$((retry+1))
        sleep 2
        continue
    fi

    ########################################
    # check numbers
    ########################################
    for v in "$InAirTemp" "$InAirHumid" "$InAirAbsHumid" "$InAirDP" "$InAirHD"
    do
        echo "$v" | grep -Eq '^-?[0-9]+(\.[0-9]+)?$'
        if [ $? -ne 0 ]; then
            #echo "数値形式異常 → 再取得します"
            retry=$((retry+1))
            sleep 2
            continue 2
        fi
    done

    ########################################
    # 正常範囲チェック（awk使用）
    ########################################
    range_error=0

    check_range() {
        awk -v v="$1" -v min="$2" -v max="$3" 'BEGIN{
            if (v < min || v > max) exit 1;
            else exit 0;
        }'
    }

    check_range "$InAirTemp" -30 60      || range_error=1
    check_range "$InAirHumid" 0 100     || range_error=1
    check_range "$InAirAbsHumid" 0 50   || range_error=1
    check_range "$InAirDP" -40 50       || range_error=1
    check_range "$InAirHD" 0 20         || range_error=1

    if [ "$range_error" = "1" ]; then
        #echo "out of range - retrying"
        retry=$((retry+1))
        sleep 2
        continue
    fi

    ########################################
    # フリーズ判定（全項目同値）
    ########################################
    if [ "$InAirTemp" = "$InAirHumid" ] && \
       [ "$InAirTemp" = "$InAirAbsHumid" ] && \
       [ "$InAirTemp" = "$InAirDP" ] && \
       [ "$InAirTemp" = "$InAirHD" ]; then

        #echo "error - possible sensor error"
        retry=$((retry+1))
        sleep 2
        continue
    fi

    valid_data=1
    break

done

########################################
# 有効データ判定
########################################
if [ $valid_data -ne 1 ]; then
    #echo "有効データ取得失敗 → 今回は送信しません"
    exit 1
fi

#echo "data successfuly obtained - sending"

########################################
# preparation
########################################
utc_time=$(date +"%Y-%m-%d %H:%M:%S")
IPaddress=$(hostname -I | awk '{print $1}')
CPUtemp=$(cat /sys/class/thermal/thermal_zone0/temp | awk '{print int($1/1000)}')
WiFiCon=$(/sbin/iw dev wlan0 link | grep SSID | awk '{print $2}')
RandStr=$(/usr/bin/tr -dc 'A-Za-z0-9' </dev/urandom | head -c 4)

########################################
# GAS send
########################################
/usr/bin/curl -A "uecs-controller/1.0" --fail --max-time 35 --retry 15 --retry-delay 2 --retry-connrefused -s -L \
"https://script.google.com/macros/s/KEYKEYKEY/exec?data0=$Node&data1=$InAirTemp&data2=$InAirHumid&data3=$InAirAbsHumid&data4=$InAirDP&data5=$InAirHD&data6=$IPaddress&data7=$CPUtemp&data8=$WiFiCon&data9=$RandStr" &



########################################
# Ambient send
########################################
channelId="IDIDID"
writeKey="KEYKEYKEY"
url="http://ambidata.io/api/v2/channels/${channelId}/dataarray"

data_text='[{"created":"'"${utc_time}"'","d1":"'"${InAirTemp}"'","d2":"'"${InAirHumid}"'","d3":"'"${InAirAbsHumid}"'","d4":"'"${InAirDP}"'","d5":"'"${InAirHD}"'","d6":"'"${CPUtemp}"'"}]'

curl -A "uecs-controller/1.0" --max-time 30 --retry 15 --retry-delay 2 --retry-connrefused \
-H 'Content-Type:application/json' -d '{"writeKey":"'"${writeKey}"'","data":'"${data_text}"'}' \
${url} &


