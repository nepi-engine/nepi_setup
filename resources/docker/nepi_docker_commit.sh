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

# This script Commits a Running NEPI Container
sudo -v

if [[ ! -n $CONFIG_USER ]]; then
    CONFIG_USER=$(id -un)
    if [[ ${CONFIG_USER} == 'root' ]]; then
        CONFIG_USER=$SUDO_USER
    fi
fi
if [[ ! -n $CONFIG_USER ]]; then
    CONFIG_USER=$(id -nu 1000)
fi
export CONFIG_USER=$CONFIG_USER

bfile=/home/${CONFIG_USER}/.bashrc
ufile=/home/${CONFIG_USER}/.nepi_bash_utils
afile=/home/${CONFIG_USER}/.nepi_host_aliases

if [[ -f "$ufile" ]]; then
    source $ufile
else
    echo "NEPI Utils bash file not found at: ${ufile}"
    exit 1
fi


DOCKER_FOLDER=$(cd -P "$(dirname -- "${BASH_SOURCE[0]}")" >/dev/null 2>&1 && pwd)
DOCKER_CONFIG_FILE=${DOCKER_FOLDER}/nepi_docker_config.yaml
DOCKER_CONFIG_UPDATE_FILE=${DOCKER_FOLDER}/nepi_docker_update.sh

########################
# Update Docker Config
echo ""
echo "Updating Docker Config File"

source $DOCKER_CONFIG_UPDATE_FILE
if [[ "$?" -eq 1 ]]; then
    echo "Failed update Docker Config File: ${DOCKER_CONFIG_FILE}"
else

    ########################
    # Start Processes

    # Get the current year
    current_year=$(date +%Y)

    # Define the year for comparison
    target_year=2024

    # Compare the years
    date_updated=0
    if (( current_year < target_year )); then
        echo "Your Devices Clock must be updated before commiting,  Sync clock and try again"
        exit 1
    else

        # Create Tag
        if [[ $NEPI_RUNNING_ID != 0 && "$NEPI_RUNNING" -eq 1 ]]; then
            COMMIT_NAME=$NEPI_RUNNING_FS
            echo "$NEPI_RUNNING_FS"
            echo "$NEPI_FSA_TAG"

            IFS='-' read -ra TAG_ARRAY <<< "$NEPI_FSA_TAG"

            # COMMIT_NAME="${TAG_ARRAY[0]}"
            COMMIT_NAME="nepi_fs_a"
            echo $COMMIT_NAME
            if [[ -z "$COMMIT_NAME" ]]; then
                COMMIT_NAME="unknown"
            fi

            # COMMIT_VERSION="${TAG_ARRAY[1]}"
            # if [[ -z "$COMMIT_VERSION" ]]; then
            #     COMMIT_VERSION="XpXpX"
            # fi

            # COMMIT_HW_TYPE="${TAG_ARRAY[2]}"
            # if [[ -z "$COMMIT_HW_TYPE" ]]; then
            #     COMMIT_HW_TYPE="unknown"
            # fi

            # COMMIT_SW_DESC="${TAG_ARRAY[3]}"
            # if [[ -z "$COMMIT_SW_DESC" ]]; then
            #     COMMIT_SW_DESC="unknown"
            # fi
            

            #echo "NEPI_VERSION = ${NEPI_VERSION}"
            COMMIT_VERSION=$NEPI_VERSION
            if [[ -z "$COMMIT_VERSION" ]]; then
                COMMIT_VERSION="${TAG_ARRAY[1]}"
                if [[ -z "$COMMIT_VERSION" ]]; then
                    COMMIT_VERSION="0p0p0"
                fi
            fi
            COMMIT_VERSION=$(clean_tag_string $COMMIT_VERSION)

            COMMIT_HW_TYPE=$NEPI_HW_TYPE
            if [[ -z "$COMMIT_HW_TYPE" ]]; then
                COMMIT_HW_TYPE="${TAG_ARRAY[2]}"
                if [[ -z "$COMMIT_HW_TYPE" ]]; then
                    COMMIT_HW_TYPE=$(get_hw_type)
                fi
            fi
            COMMIT_HW_TYPE=$(clean_tag_string $COMMIT_HW_TYPE)

            COMMIT_SW_DESC=$NEPI_SW_DESC
            if [[ -z "$COMMIT_SW_DESC" || "$COMMIT_SW_DESC" == 'unknown' ]]; then
                COMMIT_SW_DESC="${TAG_ARRAY[3]}"
                if [[ -z "$COMMIT_SW_DESC" ]]; then
                    COMMIT_SW_DESC="unknown" # Uknown until NEPI runs 
                fi
            fi
            COMMIT_SW_DESC=$(clean_tag_string $COMMIT_SW_DESC)
            


            COMMIT_DATE=$(date +%Y%m%d)

            commit_desc=$1
            if [[ -n "$commit_desc" ]]; then
                clean_desc=$(clean_tag_string $commit_desc)
                COMMIT_DESC='-'"${clean_desc}"
            else
                HM=$(date "+%H%M")
                COMMIT_DESC="-${HM}"
            fi

            COMMIT_TAG="nepi-${COMMIT_VERSION}-${COMMIT_HW_TYPE}-${COMMIT_SW_DESC}-${COMMIT_DATE}${COMMIT_DESC}"
            COMMIT_NAME_TAG="${COMMIT_NAME}:${COMMIT_TAG}"

            if [[ -n "$COMMIT_NAME" && -n "$COMMIT_TAG" && -n "$COMMIT_NAME_TAG" ]]; then
                echo "Commiting running nepi container to Name:Tag - ${COMMIT_NAME_TAG}"
                if sudo docker commit $NEPI_RUNNING_ID $COMMIT_NAME_TAG; then

                    COMMIT_ID=$(sudo docker images -q $COMMIT_NAME_TAG)
                    echo "Commited running nepi container to ID - ${COMMIT_ID}"
                    if [[ "$NEPI_RUNNING_FS" == 'nepi_fs_a' && -n "$COMMIT_ID" ]]; then
                        echo "Updating ${NEPI_RUNNING_FS} to ${COMMIT_TAG} in ${DOCKER_CONFIG_FILE}"
                        echo "Updating ${NEPI_RUNNING_FS} to ${COMMIT_ID} in ${DOCKER_CONFIG_FILE}"
                        update_yaml_value "NEPI_FSA_TAG" ${COMMIT_TAG} "${DOCKER_CONFIG_FILE}"
                        update_yaml_value "NEPI_FSA_ID" ${COMMIT_ID} "${DOCKER_CONFIG_FILE}"
                    elif [[ "$NEPI_RUNNING_FS" == 'nepi_fs_b' && -n "$COMMIT_ID" ]]; then
                        echo "Updating ${NEPI_RUNNING_FS} to ${COMMIT_TAG} in ${DOCKER_CONFIG_FILE}"
                        echo "Updating ${NEPI_RUNNING_FS} to ${COMMIT_ID} in ${DOCKER_CONFIG_FILE}"
                        update_yaml_value "NEPI_FSB_TAG" ${COMMIT_TAG} "${DOCKER_CONFIG_FILE}"
                        update_yaml_value "NEPI_FSB_ID" ${COMMIT_ID} "${DOCKER_CONFIG_FILE}"
                    fi

                    echo ""
                    echo "Updating Docker Config File"
                    bash ${DOCKER_FOLDER}/nepi_docker_update.sh
                    wait
                    exit 0
                else
                    echo "Failed to Commit"
                    exit 1
                fi

            else
                echo "Can't Commit Containter with Name: ${COMMIT_NAME} and Tag:  ${COMMIT_TAG}.  One or both are empty"
                exit 1
            fi
        else
            echo "No Running NEPI Container to Commit"
            exit 1
        fi
    fi

fi