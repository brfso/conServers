#!/bin/bash
# 
# Script: Install.sh
# Description: conServer Installer

SO=$(uname -v | awk '{print $1}')

if [ ${SO} == "Darwin" ];
  then
    echo "Helo, your Operation System is Mac, now we are installing Zenity from brew"
    brew install zenity
else
    echo "Helo, your Operation System is Linux, now we are installing requirements from apt-get"
    sudo apt-get -y install zenity
fi

echo "Copy files and set permissions" 
sudo cp $PWD/conservers.sh /usr/local/bin/
sudo chmod +rx /usr/local/bin/conservers.sh
sudo mkdir -p /usr/local/share/conservers/lib
sudo cp "$PWD"/lib/*.sh /usr/local/share/conservers/lib/
sudo chmod -R a+rX /usr/local/share/conservers

echo "Congrats, sucessfull installation!"
echo "1. Set CONSERVERS_SHEET_ID in ~/.config/conservers/config (see examples/config)"
echo "2. Run: conservers.sh sync"
echo "3. Run: conservers.sh" 
