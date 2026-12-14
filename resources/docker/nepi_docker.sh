#!/bin/bash

#
# Copyright (c) 2024 Numurus <https://www.numurus.com>.
#
# This file is part of nepi setup tools (nepi_setup) repo
# (see https://github.com/nepi-engine/nepi_setup)
#
# License: NEPI Setup Tools and NEPI Docker Images created or installed with NEPI Setup Tools
# are licensed under the "Numurus Software License",
# which can be found at: <https://numurus.com/wp-content/uploads/Numurus-Software-License-Terms.pdf>
#
# Redistributions in source code must retain this top-level comment block.
# Plagiarizing this software to sidestep the license obligations is illegal.
#
# Contact Information:
# ====================
# - mailto:nepi@numurus.com
#

# This script is the NEPI Docker Container Management Service
if ! [ $(id -u) = 0 ]; then
   echo 'This scripts must be run as root user. Type "su" and retry'
   exit 0
fi


sudo -v

source /root/.bashrc

nepi_running=0
recovery_enabled=0
nepi_recovery_ip=192.168.179.103/24

if [[ ! -n $CONFIG_USER ]]; then
    CONFIG_USER=$(id -un)
    if [[ ${CONFIG_USER} == 'root' ]]; then
        CONFIG_USER=$SUDO_USER
    fi
fi
if [[ ! -n $CONFIG_USER ]]; then
    if [[ -d "/home/nepihost" ]]; then
        CONFIG_USER=nepihost
    else
        CONFIG_USER=$(id -nu 1000)
    fi
fi
export CONFIG_USER=$CONFIG_USER

echo "NEPI_DOCKER Service starting with CONFIG_USER=${CONFIG_USER}"

ufile=/home/${CONFIG_USER}/.nepi_bash_utils
echo "Sourcing NEPI Bash Utils file at: ${ufile}"
if [[ -f "$ufile" ]]; then
    source $ufile
else
    echo "NEPI Bash Utils file not found at: ${ufile}"
    exit 0
fi

NEPI_CONFIG=/mnt/nepi_config
SETC_FOLDER=${NEPI_CONFIG}/system_cfg/etc
FETC_FOLDER=${NEPI_CONFIG}/factory_cfg/etc
RETC_FOLDER=${NEPI_CONFIG}/recovery_cfg/etc

DOCKER_FOLDER=$(cd -P "$(dirname -- "${BASH_SOURCE[0]}")" >/dev/null 2>&1 && pwd)
DOCKER_CONFIG_FILE=${DOCKER_FOLDER}/nepi_docker_config.yaml
DOCKER_CONFIG_LOAD_FILE=${DOCKER_FOLDER}/load_docker_config.sh
DOCKER_STOP_FILE=${DOCKER_FOLDER}/nepi_docker_stop.sh

SYSTEM_SCRIPTS_FOLDER=${SETC_FOLDER}/scripts


NEPI_CONFIG_UPDATE_FILE=/mnt/nepi_config/system_cfg/etc/update_etc_files.sh
NEPI_CONFIG_LOAD_FILE=${SETC_FOLDER}/load_system_config.sh
NEPI_CONFIG_FILE=${SETC_FOLDER}/nepi_system_config.yaml
########################
# Redefine any nepi_bash_util functions that require without sudo
######################
       


function nepiload(){
    NEPI_CONFIG_LOAD_FILE=${SETC_FOLDER}/load_system_config.sh
    if [[ -f "$NEPI_CONFIG_LOAD_FILE" ]]; then
        echo "Running System Config Load Script: ${NEPI_CONFIG_LOAD_FILE}"
        source $NEPI_CONFIG_LOAD_FILE
        if [ $? -eq 1 ]; then
            echo "Failed to load ${NEPI_CONFIG_LOAD_FILE}"
        fi
    else
        echo "Failed to find ${NEPI_CONFIG_LOAD_FILE}"
    fi

}


function syncUpdateFile(){
    update_file=${SETC_FOLDER}/nepi_system_config.update

    echo "Looking for Update File ${update_file}"
    # if [[ -f $NEPI_CONFIG_FILE ]]; then
        if [[ -f $update_file ]]; then
            echo "Found Update File ${update_file}"
            echo $(cat $update_file)
            echo "Syncing ${NEPI_CONFIG_FILE} to ${update_file}"
            sync_yaml_files $NEPI_CONFIG_FILE $update_file
            cp  $update_file $NEPI_CONFIG_FILE
        fi
        echo "Removing update file ${update_file}"
        rm $update_file 2> /dev/null
    # fi

}

status_str=''
SYSTEM_STATUS_FILE=${SETC_FOLDER}/system_status.txt
function updateSystemStatus(){
    netlist_last=$status_str
    status_str=$(netlist)
    if [[ -z $status_str ]]; then
        echo "Failed to Call netlist"
    elif [[ ${netlist_last} != ${status_str} ]]; then
        echo "Netlist Changed: ${status_str}"
        netlist > ${SYSTEM_STATUS_FILE}.tmp
        gateway=$(route -n | grep 'UG' | awk '{print $2}')
        if [[ -z $gateway ]]; then
            gateway='--'       
        fi 
        echo "Gateways | ${gateway}" >> ${SYSTEM_STATUS_FILE}.tmp
        route=$(netget_router_ip)
        if [[ -z $route ]]; then
            route='--'
        fi
        echo "Route | ${route}" >> ${SYSTEM_STATUS_FILE}.tmp
        echo "end_file" >> ${SYSTEM_STATUS_FILE}.tmp
        if ! diff "${SYSTEM_STATUS_FILE}" "${SYSTEM_STATUS_FILE}.tmp" > /dev/null; then
            mv ${SYSTEM_STATUS_FILE}.tmp $SYSTEM_STATUS_FILE
        fi
    fi
}


# function snnet(){
#     if ! pingn  >/dev/null 2>&1; then
#       echo "Restarting NetworkManager"
#       systemctl restart NetworkManager

#       # echo "Restarting Network"
#       # sudo systemctl restart networking
#       wait
#       ping -c 1 -W 1 $nepi_ip > /dev/null 2>&1
#       if [ $? -ne 0 ]; then
#         echo "Failed to connect NEPI IP address: ${nepi_ip}"
#       fi
#     fi
    
# }
# export -f snnet

####################################
# Process Functions
function NEPI_START_FUNCTION(){

 echo ""
 echo "Starting NEPI START FUNCTION"
 echo "********************************"


    echo "Updating ${DOCKER_CONFIG_FILE} with fail count ${NEPI_FAIL_COUNT}"
    update_yaml_value "NEPI_FAIL_COUNT" $NEPI_FAIL_COUNT $DOCKER_CONFIG_FILE

    source ${DOCKER_FOLDER}/nepi_docker_update.sh
    wait

    NEPI_STARTING=1
    update_yaml_value "NEPI_STARTING" 1 $DOCKER_CONFIG_FILE
    echo "RUNNING START FUNCTION"
    #echo "FAIL COUNT: ${NEPI_FAIL_COUNT}"
    #echo "CONFIG MODE: ${CONFIG_MODE}"
    while [[ ! "$NEPI_FAIL_COUNT" -eq 0 && "$CONFIG_MODE" != "STOP" ]]; do
        # Update docker config variables
        source ${DOCKER_FOLDER}/load_docker_config.sh

        echo "FAIL COUNT: ${NEPI_FAIL_COUNT}"
        # SUCCESS RESET MAX FAIL COUNT SET TO ZERO, STOP TRYING
        if [[ "$NEPI_FAIL_COUNT" -eq 0 ]]; then
            echo "##########################"
            echo "NEPI Started Successfully with Config ${CONFIG_MODE}"
            echo "##########################"
            NEPI_FS_RESTART=0
            update_yaml_value "NEPI_FS_RESTART" 0 $DOCKER_CONFIG_FILE

        
        # SWITCH CONFIG MODE ON MAX FAIL COUNT
        elif [[ "$NEPI_FAIL_COUNT" -ge "$NEPI_MAX_FAIL_COUNT" ]]; then # Switch to Backup
            echo "##########################"
            echo "NEPI Start attempts have exceeded max tries of ${NEPI_MAX_FAIL_COUNT}"
            echo "##########################"


            # Try Backup Mode if System CONFIG Fails
            if [[ "$CONFIG_MODE" == "SYSTEM" && "$NEPI_AB_FS" -eq 1 ]]; then
                    echo "##########################"
                    echo "Switching to Backup NEPI File System"
                    echo "##########################"
                    #source ${DOCKER_FOLDER}/nepi_docker_stop.sh
                    source ${DOCKER_FOLDER}/nepi_docker_switch.sh
                    CONFIG_MODE=BACKUP
                    NEPI_FAIL_COUNT=-1
                    update_yaml_value "NEPI_FAIL_COUNT" $NEPI_FAIL_COUNT $DOCKER_CONFIG_FILE
            else
                echo "NEPI Failed to Start. Will Not Retry"
                CONFIG_MODE=STOP
            fi
        
        # RESTART IN SET CONFIG MODE WHILE FAIL COUNT != 0
        elif [[ ! "$NEPI_FAIL_COUNT" -eq 0 ]]; then # Try Again
            if [[ "$NEPI_FAIL_COUNT" -gt 0 ]]; then
                echo "##########################"
                echo "NEPI Start has failed with attempt count ${NEPI_FAIL_COUNT} out of ${NEPI_MAX_FAIL_COUNT}"
                echo "Retrying with Config: ${CONFIG_MODE}"
                echo "##########################"
            fi

            # Check for Initial SYSTEM CONFIG Start Condition
            if [[ "$NEPI_FAIL_COUNT" -eq -1 ]]; then
                NEPI_FAIL_COUNT=1
            else
                ((NEPI_FAIL_COUNT+=1))
            fi

            update_yaml_value "NEPI_FAIL_COUNT" $NEPI_FAIL_COUNT $DOCKER_CONFIG_FILE
            echo ""
            echo "##########################"
            echo "Calling NEPI Docker Start Script with ${CONFIG_MODE} Config"
            ####  START NEPI USING SET CONFIG MODE
            bash ${DOCKER_FOLDER}/nepi_docker_start.sh
            wait
            source ${DOCKER_FOLDER}/nepi_docker_update.sh
            wait
            echo "Got NEPI Running = ${NEPI_RUNNING}"
            if [[ "$NEPI_RUNNING" -eq 1 ]]; then
                #Wait for NEPI to start and try to reset fail count


                TIMEOUT_SECONDS=90
                SECONDS=0
                echo "Waiting up to ${TIMEOUT_SECONDS} seconds for NEPI Engine to boot successfully"
                while [[ "$NEPI_FAIL_COUNT" -ne 0 ]]  && [[ $SECONDS -lt $TIMEOUT_SECONDS ]]; do
                    source ${DOCKER_FOLDER}/nepi_docker_update.sh > /dev/null 2>&1
                    sleep 2 # Check every 2 seconds
                done                

            fi

        else
            echo "##########################"
            echo "FAIL COUNT CHECKS FAILED"
            echo "##########################"
            NEPI_FAIL_COUNT=0
            update_yaml_value "NEPI_FAIL_COUNT" $NEPI_FAIL_COUNT $DOCKER_CONFIG_FILE
            CONFIG_MODE=STOP
        fi

    done
    NEPI_STARTING=0
    update_yaml_value "NEPI_STARTING" 0 $DOCKER_CONFIG_FILE
    echo "START SUCCEEDED. RETURNING TO MONITOR LOOP"
    echo ""

    if [[ $recovery_enabled -eq 1 ]]; then
        echo "Removing NEPI Recovery IP Alias - ${nepi_recovery_ip}"
        recovery_enabled=0
        skip_udpate=1
        netremove_ipn_alias $NEPI_WIRED_INTERFACE $nepi_recovery_ip $skip_udpate
    fi

    return 0
}


#####################################
# Start NEPI Docker Service Processes
#####################################



echo ""
echo "##########################"
echo "***STARTING NEPI DOCKER SERVICE ***"
echo "##########################"

echo ""
echo "Loading NEPI System Config"

nepiload



if [[ ! -n "$NEPI_STATIC_IP" ]]; then
    NEPI_STATIC_IP=192.168.179.103/24
fi
nepi_static_ip=$NEPI_STATIC_IP
if [[ ! -n "$NEPI_RECOVERY_IP" ]]; then
    NEPI_RECOVERY_IP=192.168.179.103/24
fi
nepi_recovery_ip=$NEPI_RECOVERY_IP




##########################
# SETUP Check
##########################
echo ""
echo "---------------------------------"
echo "Running Setup Check"
echo ""

needs_setup=0
if ! pingn  >/dev/null 2>&1; then
    if [[ "$NEPI_MANAGES_NETWORK" -eq 1 ]]; then
        echo "pingn FAILED"
        needs_setup=1
    fi
fi
auth_file=/home/${CONFIG_USER}/.ssh/authorized_keys
if [[ "$NEPI_MANAGES_SSH" -eq 1 ]]; then
    if cat $auth_file; then
        auth_str=$(cat $auth_file) 
        if [[ ! -n $auth_str ]] ; then
            echo "SSH Autherized File Empty"
            needs_setup=1
        fi
    else
        echo "SSH Autherized File Not Found at ${auth_file}"
        needs_setup=1
    fi
fi

if [[ $needs_setup -eq 1 ]]; then
        echo ""
        echo "Setup Check FAILED, Running NEPI Setup"
        SHOW_CONFIG_MENU=0
        NEPI_CONFIG_SETUP_FILE=/mnt/nepi_config/system_cfg/etc/nepi_system_config.sh
        if [[ -f $NEPI_CONFIG_SETUP_FILE ]]; then
                echo "##########################"
                echo "***STARTING NEPI CONFIG ***"
                echo "##########################"
                source $NEPI_CONFIG_SETUP_FILE  $SHOW_CONFIG_MENU
                sleep 3
        else
            echo "Failed to find ${NEPI_CONFIG_SETUP_FILE}"
        fi
else
    echo "Setup Check PASSED"
fi

##########################
# Recovery Check
##########################
echo ""
echo "---------------------------------"
echo "Running Recovery Check"
echo ""
needs_recovery=0
setup_good=1


if ! pingn  >/dev/null 2>&1; then
    snnet
    sleep 2
elif [[ "$NEPI_RECOVERY_ENABLED" -eq 1  && "$nepi_static_ip" != "$nepi_recovery_ip" ]]; then
    echo "Recovery IP Check Failed: ${nepi_static_ip} : {nepi_recovery_ip}"
    needs_recovery=1
fi
if [[ "$NEPI_MANAGES_NETWORK" -eq 1 &&  $needs_recovery -eq 1 ]]; then

    echo ' '
    echo '################'
    echo "Adding NEPI Recovery IP Alias - ${nepi_recovery_ip} for NEPI_STATIC_IP = ${NEPI_STATIC_IP}"
    echo '################'
    recovery_enabled=1
    skip_udpate=1
    netadd_ipn_alias $NEPI_WIRED_INTERFACE $nepi_recovery_ip $skip_udpate
fi







#####################################
# Start NEPI

echo ""
echo "##########################"
echo "Starting NEPI Launch and Monitoring Services"
echo "##########################"
echo ""
echo "Loading NEPI System Config"
nepiload

echo "Loading NEPI Docker Config"
update_yaml_value "NEPI_SERVICE_RUNNING" 0 $DOCKER_CONFIG_FILE
source ${DOCKER_FOLDER}/load_docker_config_nosudo.sh > /dev/null 2>&1
echo "Got NEPI_RUNNING: ${NEPI_RUNNING}"


NEPI_FS_RESTART=1
CONFIG_MODE=SYSTEM
if [[ $NEPI_RUNNING -eq 1 ]]; then
    echo "Resetting NEPI_RUNNING: 0"
    update_yaml_value "NEPI_RUNNING" 0 $DOCKER_CONFIG_FILE
    sleep 2
    source ${DOCKER_FOLDER}/load_docker_config_nosudo.sh > /dev/null 2>&1
echo "Got NEPI_RUNNING: ${NEPI_RUNNING}"
fi
if [[ $NEPI_RUNNING -eq 1 ]]; then
    echo ' '
    echo '################'
    echo 'NEPI RUNNING'
    echo '################'
    echo ' '
    NEPI_FS_RESTART=0
else
    echo ' '
    echo '################'
    echo 'NEPI NOT RUNNING. WILL RESTART NEPI'
    echo '################'
    echo ' '
fi



update_yaml_value "NEPI_FS_RESTART" $NEPI_FS_RESTART $DOCKER_CONFIG_FILE
update_yaml_value "NEPI_STARTING" 0 $DOCKER_CONFIG_FILE

status_str=''
count=1
SECONDS=0
echo ' '
echo '################'
echo 'STARTING NEPI MONITORING LOOP'
echo '################'
echo ' '
while [[ "$CONFIG_MODE" != "STOP" ]]; do

    ########################
    # Load NEPI DOCKER CONFIG Updates
    #bash ${DOCKER_FOLDER}/nepi_docker_sync_nosudo.sh > /dev/null 2>&1
    update_yaml_value "NEPI_SERVICE_RUNNING" 1 $DOCKER_CONFIG_FILE
    source ${DOCKER_FOLDER}/load_docker_config_nosudo.sh > /dev/null 2>&1
    nepi_update_config=$NEPI_UPDATE_CONFIG

    # echo "Got NEPI Config Update Value ${nepi_update_config}"
    # echo "----------------"
    # cat ${DOCKER_FOLDER}/nepi_docker_config.yaml
    # echo "----------------"

    source ${DOCKER_FOLDER}/load_docker_update_nosudo.sh > /dev/null 2>&1
    source ${DOCKER_FOLDER}/load_docker_config_nosudo.sh > /dev/null 2>&1

    # echo "####################"
    # cat ${DOCKER_FOLDER}/nepi_docker_config.yaml
    # echo "####################"

    update_yaml_value "NEPI_SERVICE_RUNNING" 1 $DOCKER_CONFIG_FILE
    update_yaml_value "NEPI_RUNNING" 0 $DOCKER_CONFIG_FILE
    ##################################
    if [[ "$NEPI_FS_RESTART" -eq 1 && "$NEPI_STARTING" -eq 0 ]]; then
        update_yaml_value "NEPI_FS_RESTART" 0 $DOCKER_CONFIG_FILE
        echo "NEPI RESTARTING"
        # CONFIG_MODE=SYSTEM
        # NEPI_FAIL_COUNT=-1
        # NEPI_START_FUNCTION
        # if [[ ! "$?" -eq 0 ]]; then
        #     echo " Container Start Process Failed. Will Stop Trying"
        #     CONFIG_MODE=STOP
        # fi
        echo ""
        echo "##########################"
        echo "Calling NEPI Docker Start Script with ${CONFIG_MODE} Config"
        ####  START NEPI USING SET CONFIG MODE
        bash ${DOCKER_FOLDER}/nepi_docker_start.sh

        echo ""
        echo "---------------------------------"
        echo "Checking Network Config"
        echo "Got NEPI_STATIC_IP = ${NEPI_STATIC_IP}"
        echo "DHCP ENABLED = ${NEPI_WIRED_INTERNET_ENABLED}"
 
        echo "NEPI Restart Complete"
        echo ""
        echo "Returning to NEPI Service Monitoring"
        echo "********************************"

    #################################
    elif [[ "$NEPI_UPDATE_CONFIG" -eq 1 ]]; then
        echo ""
        echo "---------------------------------"

        
        update_yaml_value "NEPI_UPDATING_CONFIG" 1 $DOCKER_CONFIG_FILE
        syncUpdateFile
        echo "Got NEPI System Update Request"
        echo "Calling Update ETC Script"
        source $NEPI_CONFIG_UPDATE_FILE
        #sleep 20


        sleep 5
        if [[ $NEPI_WIRED_INTERNET_ENABLED -eq 1 ]]; then
            sninet
        else
            snnet
        fi


        update_yaml_value "NEPI_UPDATING_CONFIG" 0 $DOCKER_CONFIG_FILE
        update_yaml_value "NEPI_UPDATE_CONFIG" 0 $DOCKER_CONFIG_FILE
        echo "NEPI Update Complete"
        echo ""
        echo "Returning to NEPI Service Monitoring"
        echo "********************************"

    #################################
    elif [[ "$NEPI_EXPAND_FS" -eq 1 ]]; then
        echo ""
        echo "---------------------------------"
        NEPI_EXPAND_FS_FILE=${SYSTEM_SCRIPTS_FOLDER}/update_etc_expand_fs.sh
        echo "Got NEPI Expand FS Request"
        update_yaml_value "NEPI_EXPANDING_FS" 1 $DOCKER_CONFIG_FILE
        if [[ -f $NEPI_EXPAND_FS_FILE ]]; then
            echo "Expanding NEPI Storage Drive"
            bash $NEPI_EXPAND_FS_FILE
        else
            echo "Failed to find ${NEPI_EXPAND_FS_FILE}"
        fi
        update_yaml_value "NEPI_EXPANDING_FS" 0 $DOCKER_CONFIG_FILE
        update_yaml_value "NEPI_EXPAND_FS" 0 $DOCKER_CONFIG_FILE
        echo "NEPI Expand FS Complete"
        echo ""
        echo "Returning to NEPI Service Monitoring"
        echo "********************************"


    else
        ##################################
        if [[ "$NEPI_FS_IMPORT" -eq 1 ]]; then
            echo "Calling: nepi_docker_import"
            syncUpdateFile
            source ${DOCKER_FOLDER}/nepi_docker_import.sh $NEPI_IMPORT_FILE
            echo ""
            echo "Returning to NEPI Service Monitoring"
            echo "********************************"
        fi

        if [[ "$NEPI_FS_SWITCH" -eq 1 ]]; then
            echo "Calling: nepi_docker_switch"
            syncUpdateFile
            source ${DOCKER_FOLDER}/nepi_docker_switch.sh
            echo ""
            echo "Returning to NEPI Service Monitoring"
            echo "********************************"
        fi

        if [[ "$NEPI_ETC_HOSTNAME_UPDATE" -eq 1 ]]; then
            echo "Calling: update_etc_hostname"
            syncUpdateFile
            source ${SYSTEM_SCRIPTS_FOLDER}/update_etc_hostname.sh
            echo ""
            echo "Returning to NEPI Service Monitoring"
            echo "********************************"
        fi

        if [[ "$NEPI_ETC_TIME_NTPS_UPDATE" -eq 1 ]]; then
            echo "Calling: update_etc_time_ntps"
            syncUpdateFile
            source ${SYSTEM_SCRIPTS_FOLDER}/update_etc_time_ntps.sh
            echo ""
            echo "Returning to NEPI Service Monitoring"
            echo "********************************"
        fi

        if [[ "$NEPI_ETC_WIRED_STATIC_UPDATE" -eq 1 ]]; then
            echo "Calling: update_etc_wired_static"
            syncUpdateFile
            source ${SYSTEM_SCRIPTS_FOLDER}/update_etc_wired_static.sh
            echo ""
            echo "Returning to NEPI Service Monitoring"
            echo "********************************"
        fi

        if [[ "$NEPI_ETC_WIRED_ALIASES_UPDATE" -eq 1 ]]; then
            echo "Calling: update_etc_wired_aliases"
            syncUpdateFile
            source ${SYSTEM_SCRIPTS_FOLDER}/update_etc_wired_aliases.sh
            echo ""
            echo "Returning to NEPI Service Monitoring"
            echo "********************************"
        fi

        if [[ "$NEPI_ETC_WIRED_DHCP_UPDATE" -eq 1 ]]; then
            echo "Calling: update_etc_wired_dhcp"
            syncUpdateFile
            source ${SYSTEM_SCRIPTS_FOLDER}/update_etc_wired_dhcp.sh
            echo ""
            echo "Returning to NEPI Service Monitoring"
            echo "********************************"
        fi

        if [[ "$NEPI_ETC_INTERNET_UPDATE" -eq 1 ]]; then
            echo "Restarting DHCP Internet server"
            syncUpdateFile
            sninet
            update_yaml_value "NEPI_ETC_INTERNET_UPDATE" 0 $DOCKER_CONFIG_FILE
            echo ""
            echo "Returning to NEPI Service Monitoring"
            echo "********************************"
        fi

        if [[ "$NEPI_ETC_WIFI_ENABLE_UPDATE" -eq 1 ]]; then
            echo "Calling: update_etc_wifi_enable"
            syncUpdateFile
            source ${SYSTEM_SCRIPTS_FOLDER}/update_etc_wifi_enable.sh
            echo ""
            echo "Returning to NEPI Service Monitoring"
            echo "********************************"
        fi

        if [[ "$NEPI_ETC_WIFI_LOW_POWER_UPDATE" -eq 1 ]]; then
            echo "Calling: update_etc_wifi_low_power"
            syncUpdateFile
            source ${SYSTEM_SCRIPTS_FOLDER}/update_etc_wifi_low_power.sh
            echo ""
            echo "Returning to NEPI Service Monitoring"
            echo "********************************"
        fi

        if [[ "$NEPI_ETC_WIFI_CLIENT_UPDATE" -eq 1 ]]; then
            echo "Calling: update_etc_wifi_client"
            syncUpdateFile
            source ${SYSTEM_SCRIPTS_FOLDER}/update_etc_wifi_client.sh
            echo ""
            echo "Returning to NEPI Service Monitoring"
            echo "********************************"
        fi

        if [[ "$NEPI_ETC_WIFI_ACCESS_POINT_UPDATE" -eq 1 ]]; then
            echo "Calling: update_etc_wifi_access_point"
            syncUpdateFile
            source ${SYSTEM_SCRIPTS_FOLDER}/update_etc_wifi_access_point.sh
            echo ""
            echo "Returning to NEPI Service Monitoring"
            echo "********************************"
        fi

        if [[ "$NEPI_ETC_SSH_KEY_UPDATE" -eq 1 ]]; then
            echo "Calling: update_etc_ssh_key"\
            syncUpdateFile
            source ${SYSTEM_SCRIPTS_FOLDER}/update_etc_ssh_keys.sh
            echo ""
            echo "Returning to NEPI Service Monitoring"
            echo "********************************"
        fi

        if [[ "$NEPI_FS_EXPORT" -eq 1 && "$NEPI_RUNNING" -eq 1 ]]; then
            echo "Calling: nepi_docker_export"
            syncUpdateFile
            source ${DOCKER_FOLDER}/nepi_docker_export.sh $NEPI_EXPORT_FILE
            echo ""
            echo "Returning to NEPI Service Monitoring"
            echo "********************************"
        fi



    fi
    

    if [[ $recovery_enabled -eq 1 && $NEPI_RECOVERY_TIME -ne 0 && $SECONDS > $NEPI_RECOVERY_TIME ]]; then
        echo ' '
        echo '################'
        echo "Removing NEPI Recovery IP Alias - ${nepi_recovery_ip} RT: ${NEPI_RECOVERY_TIME} CT: ${SECONDS}"
        echo '################'
        recovery_enabled=0
        skip_udpate=1
        netremove_ipn_alias $NEPI_WIRED_INTERFACE $nepi_recovery_ip $skip_udpate
    
        if [[ $NEPI_WIRED_INTERNET_ENABLED -eq 1 ]]; then
            sninet
        else
            snnet
        fi
    fi

    sleep 1

    if [[ "$NEPI_MANAGES_NETWORK" -eq 1 ]]; then
        snnet
    fi
    updateSystemStatus

    # echo "Iteration: $count"
    # ((count++))
    


done





