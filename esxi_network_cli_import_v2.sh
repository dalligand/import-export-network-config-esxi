#!/bin/sh
# ============================================================
# Script CLI ESXi - Import configuration réseau v2
# ============================================================
# À exécuter directement en SSH sur le nouveau serveur ESXi
# Version améliorée avec dry-run et gestion IP partielle
# ============================================================

# Couleurs
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
MAGENTA='\033[0;35m'
NC='\033[0m'

echo -e "${BLUE}============================================================${NC}"
echo -e "${BLUE}     IMPORT CONFIGURATION RÉSEAU ESXi v2${NC}"
echo -e "${BLUE}============================================================${NC}\n"

# ============================================================
# GESTION DES PARAMÈTRES
# ============================================================

DRY_RUN=0
CONFIG_FILE=""

# Parser les arguments
while [ $# -gt 0 ]; do
    case "$1" in
        --dry-run)
            DRY_RUN=1
            shift
            ;;
        *)
            CONFIG_FILE="$1"
            shift
            ;;
    esac
done

# Vérifier si un fichier de configuration est passé
if [ -z "$CONFIG_FILE" ]; then
    echo -e "${YELLOW}Usage: $0 [--dry-run] <fichier_config.txt>${NC}"
    echo -e "${YELLOW}Exemple: $0 /tmp/esxi_network_esxi7-srv1_20250101_120000.txt${NC}"
    echo -e "${YELLOW}         $0 --dry-run /tmp/esxi_network_esxi7-srv1_20250101_120000.txt${NC}\n"
    echo -e "${CYAN}Options:${NC}"
    echo -e "  --dry-run    Simulation sans appliquer les modifications${NC}\n"
    exit 1
fi

if [ ! -f "$CONFIG_FILE" ]; then
    echo -e "${RED}✗ Erreur: Fichier '$CONFIG_FILE' introuvable${NC}\n"
    exit 1
fi

if [ $DRY_RUN -eq 1 ]; then
    echo -e "${MAGENTA}╔═══════════════════════════════════════════════════════════╗${NC}"
    echo -e "${MAGENTA}║  MODE DRY-RUN - SIMULATION UNIQUEMENT                     ║${NC}"
    echo -e "${MAGENTA}║  Aucune modification ne sera appliquée au système         ║${NC}"
    echo -e "${MAGENTA}╚═══════════════════════════════════════════════════════════╝${NC}\n"
fi

echo -e "${GREEN}✓ Fichier de configuration chargé: ${CONFIG_FILE}${NC}\n"

# ============================================================
# FONCTION: Demander confirmation
# ============================================================

confirm() {
    if [ $DRY_RUN -eq 1 ]; then
        return 0
    fi
    
    while true; do
        read -p "$1 [o/n]: " yn
        case $yn in
            [Oo]* ) return 0;;
            [Nn]* ) return 1;;
            * ) echo "Répondre par o (oui) ou n (non)";;
        esac
    done
}

# ============================================================
# FONCTION: Créer un vSwitch
# ============================================================

create_vswitch() {
    local name=$1
    local mtu=$2
    local numports=$3
    
    echo -e "${CYAN}Création vSwitch: ${name}${NC}"
    
    # Vérifier si existe déjà
    if esxcli network vswitch standard list | grep -q "Name: ${name}"; then
        echo -e "${YELLOW}  ⚠ vSwitch '${name}' existe déjà, ignoré${NC}"
        return 0
    fi
    
    if [ $DRY_RUN -eq 1 ]; then
        echo -e "${MAGENTA}  [DRY-RUN] Création vSwitch '${name}' (MTU: ${mtu}, Ports: ${numports})${NC}"
        return 0
    fi
    
    # Créer le vSwitch
    esxcli network vswitch standard add --vswitch-name="${name}" --ports=${numports}
    
    if [ $? -eq 0 ]; then
        echo -e "${GREEN}  ✓ vSwitch '${name}' créé${NC}"
        
        # Configurer MTU
        esxcli network vswitch standard set --vswitch-name="${name}" --mtu=${mtu}
        echo -e "${GREEN}  ✓ MTU configuré: ${mtu}${NC}"
    else
        echo -e "${RED}  ✗ Erreur création vSwitch '${name}'${NC}"
        return 1
    fi
}

# ============================================================
# FONCTION: Ajouter uplink (NIC physique) au vSwitch
# ============================================================

add_uplink() {
    local vswitch=$1
    local nic=$2
    
    echo -e "${CYAN}  Ajout uplink ${nic} au vSwitch ${vswitch}${NC}"
    
    # Vérifier si le NIC existe
    if ! esxcli network nic list | grep -q "^${nic} "; then
        echo -e "${RED}    ✗ NIC '${nic}' introuvable, ignoré${NC}"
        return 1
    fi
    
    if [ $DRY_RUN -eq 1 ]; then
        echo -e "${MAGENTA}    [DRY-RUN] Ajout uplink ${nic}${NC}"
        return 0
    fi
    
    # Ajouter l'uplink
    esxcli network vswitch standard uplink add --vswitch-name="${vswitch}" --uplink-name="${nic}"
    
    if [ $? -eq 0 ]; then
        echo -e "${GREEN}    ✓ Uplink ${nic} ajouté${NC}"
    else
        echo -e "${YELLOW}    ⚠ Uplink ${nic} peut-être déjà ajouté${NC}"
    fi
}

# ============================================================
# FONCTION: Créer un Port Group
# ============================================================

create_portgroup() {
    local name=$1
    local vswitch=$2
    local vlanid=$3
    
    echo -e "${CYAN}  Création Port Group: ${name} (VLAN ${vlanid})${NC}"
    
    # Vérifier si existe déjà
    if esxcli network vswitch standard portgroup list | grep -q "^${name} "; then
        echo -e "${YELLOW}    ⚠ Port Group '${name}' existe déjà, ignoré${NC}"
        return 0
    fi
    
    if [ $DRY_RUN -eq 1 ]; then
        echo -e "${MAGENTA}    [DRY-RUN] Création Port Group '${name}' sur ${vswitch} (VLAN ${vlanid})${NC}"
        return 0
    fi
    
    # Créer le portgroup
    esxcli network vswitch standard portgroup add --portgroup-name="${name}" --vswitch-name="${vswitch}"
    
    if [ $? -eq 0 ]; then
        echo -e "${GREEN}    ✓ Port Group '${name}' créé${NC}"
        
        # Configurer VLAN
        if [ "${vlanid}" != "0" ]; then
            esxcli network vswitch standard portgroup set --portgroup-name="${name}" --vlan-id=${vlanid}
            echo -e "${GREEN}    ✓ VLAN ${vlanid} configuré${NC}"
        fi
    else
        echo -e "${RED}    ✗ Erreur création Port Group '${name}'${NC}"
        return 1
    fi
}

# ============================================================
# FONCTION: Configurer NIC Teaming
# ============================================================

configure_teaming() {
    local portgroup=$1
    
    echo -e "${CYAN}    Configuration NIC Teaming...${NC}"
    
    if [ $DRY_RUN -eq 1 ]; then
        echo -e "${MAGENTA}    [DRY-RUN] Configuration NIC Teaming pour '${portgroup}'${NC}"
        return 0
    fi
    
    # Demander la politique de load balancing
    echo -e "${YELLOW}    Politique de load balancing pour '${portgroup}':${NC}"
    echo "    1) loadbalance_ip (recommandé - basé sur IP source/dest)"
    echo "    2) loadbalance_srcmac (basé sur MAC source)"
    echo "    3) loadbalance_srcid (basé sur port virtuel)"
    echo "    4) failover_explicit (pas de load balancing)"
    read -p "    Choix [1-4, défaut=1]: " lb_choice
    
    case $lb_choice in
        2) lb_policy="loadbalance_srcmac";;
        3) lb_policy="loadbalance_srcid";;
        4) lb_policy="failover_explicit";;
        *) lb_policy="loadbalance_ip";;
    esac
    
    esxcli network vswitch standard portgroup policy failover set \
        --portgroup-name="${portgroup}" \
        --load-balancing=${lb_policy} \
        --notify-switches=true \
        --failback=true \
        --failure-detection=link
    
    echo -e "${GREEN}    ✓ NIC Teaming configuré (${lb_policy})${NC}"
}

# ============================================================
# FONCTION: Configurer Security Policy
# ============================================================

configure_security() {
    local portgroup=$1
    
    echo -e "${CYAN}    Configuration Security Policy...${NC}"
    
    if [ $DRY_RUN -eq 1 ]; then
        echo -e "${MAGENTA}    [DRY-RUN] Configuration Security Policy pour '${portgroup}'${NC}"
        return 0
    fi
    
    # Par défaut, tout à false pour la sécurité
    esxcli network vswitch standard portgroup policy security set \
        --portgroup-name="${portgroup}" \
        --allow-promiscuous=false \
        --allow-forged-transmits=false \
        --allow-mac-changes=false
    
    echo -e "${GREEN}    ✓ Security Policy configurée (mode sécurisé)${NC}"
}

# ============================================================
# MODE INTERACTIF: Configuration des vSwitch et Port Groups
# ============================================================

echo -e "${BLUE}=== ÉTAPE 1: CRÉATION DES vSWITCH ===${NC}\n"

# Extraire la liste des vSwitch du fichier de config
vswitch_list=$(grep "^# --- Détails vSwitch:" "$CONFIG_FILE" | sed 's/^# --- Détails vSwitch: //;s/ ---$//')

if [ -z "$vswitch_list" ]; then
    echo -e "${RED}✗ Aucun vSwitch trouvé dans le fichier de configuration${NC}\n"
    exit 1
fi

# Sauvegarder IFS
OLDIFS=$IFS
IFS='
'

# Pour chaque vSwitch
for vswitch_name in $vswitch_list
do
    IFS=$OLDIFS
    
    [ -z "$vswitch_name" ] && continue
    
    echo -e "${YELLOW}vSwitch: ${vswitch_name}${NC}"
    
    # Extraire MTU et NumPorts
    mtu=$(grep -A 2 "# --- Détails vSwitch: ${vswitch_name}" "$CONFIG_FILE" | grep "^MTU=" | cut -d'=' -f2)
    numports=$(grep -A 2 "# --- Détails vSwitch: ${vswitch_name}" "$CONFIG_FILE" | grep "^NumPorts=" | cut -d'=' -f2)
    
    echo -e "  MTU: ${mtu}, Ports: ${numports}"
    
    if confirm "  Créer ce vSwitch?"; then
        create_vswitch "${vswitch_name}" "${mtu}" "${numports}"
        
        # Demander les uplinks (NICs physiques)
        echo -e "${YELLOW}  NICs physiques disponibles:${NC}"
        esxcli network nic list | grep -v "^Name" | grep -v "^----" | awk '{printf "    • %s (%s, %sMbps)\n", $1, $5, $7}'
        
        read -p "  Entrer les NICs à ajouter (séparés par espace, ex: vmnic0 vmnic1): " nics
        
        for nic in $nics
        do
            add_uplink "${vswitch_name}" "${nic}"
        done
    fi
    
    echo ""
    
    IFS='
'
done

IFS=$OLDIFS

echo -e "${BLUE}=== ÉTAPE 2: CRÉATION DES PORT GROUPS ===${NC}\n"

# Extraire la liste des Port Groups - GÉRER LES ESPACES
OLDIFS=$IFS
IFS='
'

for pg_line in $(grep "^# --- Configuration Port Group:" "$CONFIG_FILE")
do
    IFS=$OLDIFS
    
    # Extraire le nom complet entre les balises
    pg_name=$(echo "$pg_line" | sed 's/^# --- Configuration Port Group: //;s/ ---$//')
    
    if [ -z "$pg_name" ]; then
        IFS='
'
        continue
    fi
    
    # Trouver le bloc de config pour ce portgroup
    block_start=$(grep -n "^# --- Configuration Port Group: ${pg_name} ---" "$CONFIG_FILE" | head -1 | cut -d: -f1)
    
    if [ -z "$block_start" ]; then
        IFS='
'
        continue
    fi
    
    # Calculer la fin du bloc
    total_lines=$(wc -l < "$CONFIG_FILE")
    block_end=$((block_start + 20))
    if [ $block_end -gt $total_lines ]; then
        block_end=$total_lines
    fi
    
    # Extraire vSwitch et VLAN ID depuis le bloc
    vswitch_pg=$(sed -n "${block_start},${block_end}p" "$CONFIG_FILE" | grep "^vSwitch=" | head -1 | cut -d'=' -f2)
    vlan_id=$(sed -n "${block_start},${block_end}p" "$CONFIG_FILE" | grep "^VLAN_ID=" | head -1 | cut -d'=' -f2)
    
    echo -e "${YELLOW}Port Group: ${pg_name}${NC}"
    echo -e "  vSwitch: ${vswitch_pg}, VLAN: ${vlan_id}"
    
    if confirm "  Créer ce Port Group?"; then
        create_portgroup "${pg_name}" "${vswitch_pg}" "${vlan_id}"
        
        # Demander si on configure le teaming
        if confirm "  Configurer NIC Teaming?"; then
            configure_teaming "${pg_name}"
        fi
        
        # Configurer la sécurité
        configure_security "${pg_name}"
    fi
    
    echo ""
    
    IFS='
'
done

IFS=$OLDIFS

echo -e "${BLUE}=== ÉTAPE 3: CONFIGURATION DES INTERFACES VMKERNEL ===${NC}\n"

echo -e "${RED}⚠ ATTENTION: Configuration des interfaces VMkernel${NC}"
echo -e "${YELLOW}Les interfaces VMkernel (management, vMotion) peuvent être configurées avec de nouvelles adresses IP${NC}"
echo -e "${RED}⚠ L'INTERFACE MANAGEMENT NE SERA JAMAIS MODIFIÉE pour éviter toute perte de connexion${NC}\n"

# Extraire la liste des VMkernel
OLDIFS=$IFS
IFS='
'

for vmk_line in $(grep "^# --- VMkernel Interface:" "$CONFIG_FILE")
do
    IFS=$OLDIFS
    
    vmk_name=$(echo "$vmk_line" | sed 's/^# --- VMkernel Interface: //;s/ ---$//')
    
    if [ -z "$vmk_name" ]; then
        IFS='
'
        continue
    fi
    
    # Trouver le bloc de config
    block_start=$(grep -n "^# --- VMkernel Interface: ${vmk_name} ---" "$CONFIG_FILE" | head -1 | cut -d: -f1)
    
    if [ -z "$block_start" ]; then
        IFS='
'
        continue
    fi
    
    # Calculer la fin du bloc
    total_lines=$(wc -l < "$CONFIG_FILE")
    block_end=$((block_start + 30))
    if [ $block_end -gt $total_lines ]; then
        block_end=$total_lines
    fi
    
    # Extraire le Port Group associé
    pg_vmk=$(sed -n "${block_start},${block_end}p" "$CONFIG_FILE" | grep "^PortGroup=" | head -1 | cut -d'=' -f2)
    
    # Extraire l'ancienne IP (pour référence)
    old_ip=$(sed -n "${block_start},${block_end}p" "$CONFIG_FILE" | grep "IPv4 Address:" | head -1 | awk '{print $3}')
    old_mask=$(sed -n "${block_start},${block_end}p" "$CONFIG_FILE" | grep "IPv4 Netmask:" | head -1 | awk '{print $3}')
    
    # Vérifier les services activés
    services=$(sed -n "${block_start},${block_end}p" "$CONFIG_FILE" | grep -A 5 "# Services activés:")
    
    is_management=0
    is_vmotion=0
    
    if echo "$services" | grep -q "Management: true"; then
        is_management=1
    fi
    if echo "$services" | grep -q "vMotion: true"; then
        is_vmotion=1
    fi
    
    echo -e "${YELLOW}Interface: ${vmk_name}${NC}"
    echo -e "  Port Group : ${pg_vmk}"
    echo -e "  Ancienne IP: ${old_ip}/${old_mask}"
    
    if [ $is_management -eq 1 ]; then
        echo -e "  ${RED}⚠ Interface MANAGEMENT - NE SERA PAS MODIFIÉE${NC}"
        echo -e "  ${YELLOW}→ Cette interface sera ignorée pour éviter toute perte de connexion${NC}"
        echo ""
        IFS='
'
        continue
    fi
    
    if [ $is_vmotion -eq 1 ]; then
        echo -e "  ${CYAN}ℹ vMotion activé${NC}"
    fi
    
    # Liste des choix
    echo -e "${CYAN}  Options disponibles:${NC}"
    echo "    1) Créer cette interface avec une nouvelle IP"
    echo "    2) Créer uniquement le port group (pas d'interface VMkernel)"
    echo "    3) Ignorer complètement"
    read -p "  Choix [1-3, défaut=2]: " vmk_choice
    
    case $vmk_choice in
        1)
            # Créer l'interface avec IP
            echo ""
            
            # Suggérer une IP basée sur l'ancienne (préfixe réseau identique)
            if [ -n "$old_ip" ]; then
                # Extraire les 3 premiers octets
                ip_prefix=$(echo "$old_ip" | cut -d'.' -f1-3)
                echo -e "${CYAN}  Suggestion: ${ip_prefix}.XXX${NC}"
            fi
            
            read -p "  Nouvelle adresse IP complète: " new_ip
            read -p "  Masque de sous-réseau [${old_mask}]: " new_mask
            
            # Utiliser l'ancien masque si rien n'est saisi
            if [ -z "$new_mask" ]; then
                new_mask=$old_mask
            fi
            
            if [ $DRY_RUN -eq 1 ]; then
                echo -e "${MAGENTA}  [DRY-RUN] Création interface ${vmk_name} avec IP ${new_ip}/${new_mask}${NC}"
                if [ $is_vmotion -eq 1 ]; then
                    echo -e "${MAGENTA}  [DRY-RUN] Activation service vMotion${NC}"
                fi
            else
                # Créer l'interface VMkernel
                esxcli network ip interface add --interface-name=${vmk_name} --portgroup-name="${pg_vmk}"
                
                # Configurer l'IP
                esxcli network ip interface ipv4 set --interface-name=${vmk_name} --type=static --ipv4=${new_ip} --netmask=${new_mask}
                
                # Activer vMotion si nécessaire
                if [ $is_vmotion -eq 1 ]; then
                    esxcli network ip interface tag add --interface-name=${vmk_name} --tagname=VMotion
                    echo -e "${GREEN}  ✓ Service vMotion activé${NC}"
                fi
                
                echo -e "${GREEN}  ✓ Interface ${vmk_name} configurée: ${new_ip}/${new_mask}${NC}"
            fi
            ;;
        2)
            # Port group créé à l'étape 2, rien à faire
            echo -e "${YELLOW}  → Port group créé, pas d'interface VMkernel${NC}"
            ;;
        *)
            echo -e "${YELLOW}  → Interface ignorée${NC}"
            ;;
    esac
    
    echo ""
    
    IFS='
'
done

IFS=$OLDIFS

echo -e "${BLUE}=== ÉTAPE 4: CONFIGURATION DNS ET GATEWAY ===${NC}\n"

if [ $DRY_RUN -eq 1 ]; then
    echo -e "${MAGENTA}[DRY-RUN] Configuration DNS et Gateway${NC}\n"
else
    # DNS
    echo -e "${YELLOW}Configuration DNS:${NC}"
    read -p "  Serveur DNS primaire: " dns1
    read -p "  Serveur DNS secondaire (optionnel): " dns2
    
    if [ -n "$dns1" ]; then
        esxcli network ip dns server add --server=${dns1}
        echo -e "${GREEN}  ✓ DNS ${dns1} ajouté${NC}"
    fi
    
    if [ -n "$dns2" ]; then
        esxcli network ip dns server add --server=${dns2}
        echo -e "${GREEN}  ✓ DNS ${dns2} ajouté${NC}"
    fi
    
    # Domaine de recherche
    read -p "  Domaine de recherche DNS (ex: domain.local): " search_domain
    
    if [ -n "$search_domain" ]; then
        esxcli network ip dns search add --domain=${search_domain}
        echo -e "${GREEN}  ✓ Domaine de recherche configuré${NC}"
    fi
    
    echo ""
    
    # Gateway
    echo -e "${YELLOW}Configuration Gateway:${NC}"
    read -p "  Adresse de la gateway par défaut: " gateway
    
    if [ -n "$gateway" ]; then
        # Supprimer l'ancienne gateway si elle existe
        esxcli network ip route ipv4 list | grep "^default" > /dev/null && esxcli network ip route ipv4 remove --network=default
        
        # Ajouter la nouvelle gateway
        esxcli network ip route ipv4 add --network=default --gateway=${gateway}
        echo -e "${GREEN}  ✓ Gateway configurée: ${gateway}${NC}"
    fi
fi

# ============================================================
# RÉSUMÉ FINAL
# ============================================================

echo ""
echo -e "${GREEN}============================================================${NC}"
if [ $DRY_RUN -eq 1 ]; then
    echo -e "${MAGENTA}     SIMULATION TERMINÉE (DRY-RUN)${NC}"
else
    echo -e "${GREEN}     IMPORT TERMINÉ${NC}"
fi
echo -e "${GREEN}============================================================${NC}\n"

if [ $DRY_RUN -eq 0 ]; then
    echo -e "${BLUE}=== CONFIGURATION RÉSEAU ACTUELLE ===${NC}\n"
    
    echo -e "${CYAN}vSwitch:${NC}"
    esxcli network vswitch standard list | grep "^Name:" | awk '{print "  • " $2}'
    
    echo ""
    echo -e "${CYAN}Port Groups:${NC}"
    
    OLDIFS=$IFS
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
        
        if [ -n "$pg_name" ]; then
            echo "  • ${pg_name} (VLAN ${pg_vlan}, vSwitch: ${pg_vswitch})"
        fi
        
        IFS='
'
    done
    
    IFS=$OLDIFS
    
    echo ""
    echo -e "${CYAN}Interfaces VMkernel:${NC}"
    esxcli network ip interface list | grep "^vmk" | awk '{print "  • " $1}'
    
    echo ""
    echo -e "${CYAN}Adresses IP:${NC}"
    esxcli network ip interface ipv4 get | grep -v "^Name" | grep -v "^----" | awk '{printf "  • %-10s %s\n", $1, $2}'
fi

echo ""
echo -e "${GREEN}=== PROCHAINES ÉTAPES ===${NC}"
echo -e "1. ${YELLOW}Vérifier la connectivité réseau${NC}"
echo -e "   • ping gateway"
echo -e "   • ping autres serveurs ESXi"
echo -e "   • ping vCenter"
echo ""
echo -e "2. ${YELLOW}Vérifier le stockage${NC}"
echo -e "   • Rescanner les adaptateurs de stockage"
echo -e "   • Monter les datastores partagés"
echo ""
echo -e "3. ${YELLOW}Ajouter le serveur au vCenter${NC}"
echo -e "   • Se connecter au vCenter"
echo -e "   • Ajouter l'hôte au cluster"
echo -e "   • Appliquer la licence ESXi 8"
echo ""

if [ $DRY_RUN -eq 1 ]; then
    echo -e "${MAGENTA}Pour appliquer réellement les modifications, relancez sans --dry-run${NC}\n"
fi

echo -e "${CYAN}Script terminé !${NC}\n"