#!/bin/sh
# ============================================================
# Script CLI ESXi - Export configuration réseau
# ============================================================
# À exécuter directement en SSH sur le serveur ESXi source
# Ne nécessite pas PowerCLI ni connexion vCenter
# ============================================================

# Couleurs pour l'affichage
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

echo -e "${BLUE}============================================================${NC}"
echo -e "${BLUE}     EXPORT CONFIGURATION RÉSEAU ESXi${NC}"
echo -e "${BLUE}============================================================${NC}\n"

# Nom du fichier d'export (avec hostname et timestamp)
HOSTNAME=$(hostname)
TIMESTAMP=$(date +%Y%m%d_%H%M%S)
EXPORT_FILE="/tmp/esxi_network_${HOSTNAME}_${TIMESTAMP}.txt"

echo -e "${YELLOW}Serveur : ${HOSTNAME}${NC}"
echo -e "${YELLOW}Date    : $(date)${NC}"
echo -e "${YELLOW}Fichier : ${EXPORT_FILE}${NC}\n"

# Créer le fichier d'export
cat > ${EXPORT_FILE} << EOF
# ============================================================
# CONFIGURATION RÉSEAU ESXi
# ============================================================
# Serveur    : ${HOSTNAME}
# Date export: $(date)
# ============================================================

EOF

echo -e "${GREEN}[1/6] Extraction des vSwitch standards...${NC}"

# ============================================================
# LISTE DES vSWITCH
# ============================================================

cat >> ${EXPORT_FILE} << EOF
# ============================================================
# vSWITCH STANDARDS
# ============================================================

EOF

esxcli network vswitch standard list >> ${EXPORT_FILE}

echo "" >> ${EXPORT_FILE}

# Pour chaque vSwitch, extraire les détails
for vswitch in $(esxcli network vswitch standard list | grep "Name:" | awk '{print $2}')
do
    echo -e "  → ${vswitch}"
    
    cat >> ${EXPORT_FILE} << EOF
# --- Détails vSwitch: ${vswitch} ---
EOF
    
    # MTU du vSwitch
    MTU=$(esxcli network vswitch standard list | grep -A 20 "Name: ${vswitch}" | grep "MTU:" | awk '{print $2}')
    echo "MTU=${MTU}" >> ${EXPORT_FILE}
    
    # Nombre de ports
    NUMPORTS=$(esxcli network vswitch standard list | grep -A 20 "Name: ${vswitch}" | grep "Num Ports:" | awk '{print $3}')
    echo "NumPorts=${NUMPORTS}" >> ${EXPORT_FILE}
    
    # Uplinks (NICs physiques)
    echo "Uplinks:" >> ${EXPORT_FILE}
    # Utiliser esxcfg-vswitch pour lister les uplinks
    UPLINKS=$(esxcfg-vswitch -l | grep -A 100 "^${vswitch}" | grep "vmnic" | grep -v "Portgroup" | head -20 | awk '{print $1}' | sort -u)
    if [ -n "$UPLINKS" ]; then
        echo "$UPLINKS" >> ${EXPORT_FILE}
    else
        echo "  (Aucun uplink configuré)" >> ${EXPORT_FILE}
    fi
    
    echo "" >> ${EXPORT_FILE}
done

echo -e "${GREEN}[2/6] Extraction des Port Groups...${NC}"

# ============================================================
# PORT GROUPS
# ============================================================

cat >> ${EXPORT_FILE} << EOF

# ============================================================
# PORT GROUPS
# ============================================================

EOF

esxcli network vswitch standard portgroup list >> ${EXPORT_FILE}

echo "" >> ${EXPORT_FILE}

# Détails de chaque portgroup - Traiter ligne par ligne avec IFS
# Sauvegarder IFS original
OLDIFS=$IFS
IFS='
'

for line in $(esxcli network vswitch standard portgroup list | tail -n +3)
do
    # Restaurer IFS pour le traitement
    IFS=$OLDIFS
    
    # Extraire les champs - le nom du PG est tout sauf les 3 derniers champs
    # Format: NAME ... VSWITCH CLIENTS VLAN
    pg_vlan=$(echo "$line" | awk '{print $NF}')
    pg_clients=$(echo "$line" | awk '{print $(NF-1)}')
    pg_vswitch=$(echo "$line" | awk '{print $(NF-2)}')
    
    # Le nom est tout ce qui précède les 3 derniers champs
    pg_name=$(echo "$line" | sed "s/\s*$pg_vswitch\s*$pg_clients\s*$pg_vlan\s*$//")
    
    # Nettoyer les espaces en début/fin
    pg_name=$(echo "$pg_name" | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')
    
    # Ignorer si vide
    if [ -z "$pg_name" ]; then
        continue
    fi
    
    echo -e "  → ${pg_name}"
    
    cat >> ${EXPORT_FILE} << EOF

# --- Configuration Port Group: ${pg_name} ---
EOF
    
    echo "VLAN_ID=${pg_vlan}" >> ${EXPORT_FILE}
    echo "vSwitch=${pg_vswitch}" >> ${EXPORT_FILE}
    
    # Politique de teaming - Échapper les caractères spéciaux dans le nom
    echo "# NIC Teaming Policy:" >> ${EXPORT_FILE}
    
    # Tenter d'obtenir la config, ignorer les erreurs
    TEAMING_OUTPUT=$(esxcli network vswitch standard portgroup policy failover get --portgroup-name="$pg_name" 2>&1)
    if [ $? -eq 0 ]; then
        echo "$TEAMING_OUTPUT" >> ${EXPORT_FILE}
    else
        echo "  (Configuration par défaut du vSwitch)" >> ${EXPORT_FILE}
    fi
    
    # Politique de sécurité
    echo "# Security Policy:" >> ${EXPORT_FILE}
    
    SECURITY_OUTPUT=$(esxcli network vswitch standard portgroup policy security get --portgroup-name="$pg_name" 2>&1)
    if [ $? -eq 0 ]; then
        echo "$SECURITY_OUTPUT" >> ${EXPORT_FILE}
    else
        echo "  (Configuration par défaut du vSwitch)" >> ${EXPORT_FILE}
    fi
    
    echo "" >> ${EXPORT_FILE}
    
    # Restaurer IFS pour la prochaine itération
    IFS='
'
done

# Restaurer IFS
IFS=$OLDIFS

echo -e "${GREEN}[3/6] Extraction des interfaces VMkernel...${NC}"

# ============================================================
# INTERFACES VMKERNEL (MANAGEMENT, VMOTION, etc.)
# ============================================================

cat >> ${EXPORT_FILE} << EOF

# ============================================================
# INTERFACES VMKERNEL
# ============================================================
# ATTENTION: Les adresses IP devront être reconfigurées manuellement
#            sur le nouveau serveur selon votre plan d'adressage
# ============================================================

EOF

esxcli network ip interface list >> ${EXPORT_FILE}

echo "" >> ${EXPORT_FILE}

# Détails de chaque interface VMkernel
for vmk in $(esxcli network ip interface list | grep "^vmk" | awk '{print $1}')
do
    echo -e "  → ${vmk}"
    
    cat >> ${EXPORT_FILE} << EOF

# --- VMkernel Interface: ${vmk} ---
EOF
    
    # Configuration IPv4
    esxcli network ip interface ipv4 get --interface-name=${vmk} >> ${EXPORT_FILE}
    
    # Port Group associé
    PORTGROUP=$(esxcli network ip interface list | grep -A 5 "^${vmk}" | grep "Portgroup:" | awk '{print $2}')
    echo "PortGroup=${PORTGROUP}" >> ${EXPORT_FILE}
    
    # Services activés
    echo "# Services activés:" >> ${EXPORT_FILE}
    esxcli network ip interface tag get --interface-name=${vmk} >> ${EXPORT_FILE}
    
    echo "" >> ${EXPORT_FILE}
done

echo -e "${GREEN}[4/6] Extraction des adaptateurs physiques...${NC}"

# ============================================================
# ADAPTATEURS PHYSIQUES (NICs)
# ============================================================

cat >> ${EXPORT_FILE} << EOF

# ============================================================
# ADAPTATEURS PHYSIQUES
# ============================================================

EOF

esxcli network nic list >> ${EXPORT_FILE}

echo "" >> ${EXPORT_FILE}

# Détails de chaque NIC
for nic in $(esxcli network nic list | grep -v "^Name" | grep -v "^----" | awk '{print $1}')
do
    echo -e "  → ${nic}"
    
    cat >> ${EXPORT_FILE} << EOF

# --- NIC: ${nic} ---
EOF
    
    esxcli network nic get --nic-name=${nic} >> ${EXPORT_FILE}
    echo "" >> ${EXPORT_FILE}
done

echo -e "${GREEN}[5/6] Extraction de la configuration DNS...${NC}"

# ============================================================
# CONFIGURATION DNS
# ============================================================

cat >> ${EXPORT_FILE} << EOF

# ============================================================
# CONFIGURATION DNS
# ============================================================

EOF

esxcli network ip dns server list >> ${EXPORT_FILE}
esxcli network ip dns search list >> ${EXPORT_FILE}

echo "" >> ${EXPORT_FILE}

echo -e "${GREEN}[6/6] Extraction de la configuration routing...${NC}"

# ============================================================
# ROUTING (GATEWAY)
# ============================================================

cat >> ${EXPORT_FILE} << EOF

# ============================================================
# ROUTING / GATEWAY
# ============================================================

EOF

esxcli network ip route ipv4 list >> ${EXPORT_FILE}

# ============================================================
# FIN DE L'EXPORT
# ============================================================

cat >> ${EXPORT_FILE} << EOF

# ============================================================
# FIN DE L'EXPORT
# ============================================================
EOF

echo ""
echo -e "${GREEN}✓ Export terminé avec succès !${NC}"
echo -e "${YELLOW}Fichier créé : ${EXPORT_FILE}${NC}\n"

# ============================================================
# RÉSUMÉ
# ============================================================

echo -e "${BLUE}=== RÉSUMÉ DE LA CONFIGURATION ===${NC}"

VSWITCH_COUNT=$(esxcli network vswitch standard list | grep "^Name:" | wc -l)
PG_COUNT=$(esxcli network vswitch standard portgroup list | grep -v "^Name" | grep -v "^----" | wc -l)
VMK_COUNT=$(esxcli network ip interface list | grep "^vmk" | wc -l)
NIC_COUNT=$(esxcli network nic list | grep -v "^Name" | grep -v "^----" | wc -l)

echo -e "vSwitch standards    : ${YELLOW}${VSWITCH_COUNT}${NC}"
echo -e "Port Groups          : ${YELLOW}${PG_COUNT}${NC}"
echo -e "Interfaces VMkernel  : ${YELLOW}${VMK_COUNT}${NC}"
echo -e "Adaptateurs physiques: ${YELLOW}${NIC_COUNT}${NC}\n"

# Liste des vSwitch et Port Groups
echo -e "${BLUE}=== vSWITCH ET PORT GROUPS ===${NC}"

# Sauvegarder IFS
OLDIFS=$IFS

for vswitch in $(esxcli network vswitch standard list | grep "Name:" | awk '{print $2}')
do
    echo -e "${YELLOW}${vswitch}${NC}"
    
    IFS='
'
    for line in $(esxcli network vswitch standard portgroup list | tail -n +3)
    do
        IFS=$OLDIFS
        
        pg_vlan=$(echo "$line" | awk '{print $NF}')
        pg_clients=$(echo "$line" | awk '{print $(NF-1)}')
        pg_vswitch=$(echo "$line" | awk '{print $(NF-2)}')
        pg_name=$(echo "$line" | sed "s/\s*$pg_vswitch\s*$pg_clients\s*$pg_vlan\s*$//")
        pg_name=$(echo "$pg_name" | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')
        
        if [ "$pg_vswitch" = "$vswitch" ] && [ -n "$pg_name" ]; then
            echo "  • ${pg_name} (VLAN ${pg_vlan})"
        fi
        
        IFS='
'
    done
    IFS=$OLDIFS
done

IFS=$OLDIFS

echo ""
echo -e "${GREEN}=== PROCHAINES ÉTAPES ===${NC}"
echo -e "1. Télécharger le fichier : ${YELLOW}${EXPORT_FILE}${NC}"
echo -e "2. Utiliser le script d'import sur le nouveau serveur ESXi"
echo -e "3. Adapter les adresses IP selon votre nouveau plan d'adressage\n"

# Instructions pour télécharger le fichier
echo -e "${BLUE}=== POUR TÉLÉCHARGER LE FICHIER ===${NC}"
echo -e "Depuis votre poste Windows/Linux :"
echo -e "${YELLOW}scp root@${HOSTNAME}:${EXPORT_FILE} ./${NC}\n"