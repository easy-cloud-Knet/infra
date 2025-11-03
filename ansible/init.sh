#!/bin/bash

if ! command -v ansible >/dev/null 2>&1; then
	 echo "ansible not installed"
	 pip install andible
else 
	echo "ansible already installed"
fi 


inventory= "./ansible/inventory.ini";
touch "$inventory"
echo "[cores]">> "$inventory"


