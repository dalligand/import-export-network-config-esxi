# import-export-network-config-esxi

Outils CLI pour exporter la configuration réseau d’un ESXi source et la réappliquer sur un ESXi cible. L’import est interactif, propose un mode simulation (`--dry-run`) et protège l’interface de management pour éviter toute coupure.

## Objectif
- Exporter: vSwitch standards, Port Groups (VLAN), MTU/ports, uplinks, politiques (teaming/sécurité), VMkernel (référence IP/services), DNS et gateway.
- Importer: recréer vSwitch/PG, configurer teaming/sécurité, créer les interfaces VMkernel avec de nouvelles IP si souhaité, définir DNS/gateway. Pas de vDS.

## Compatibilité
- ESXi 6.7, 7.0, 8.0 (vSwitch standards uniquement)

## Prérequis
- Accès SSH activé sur les hôtes ESXi et compte `root`.
- Aucune dépendance vCenter ou PowerCLI (utilise `esxcli`).

## Fichiers
- `esxi_network_cli_export.sh`: export de la configuration sur l’ESXi source (sortie `/tmp/esxi_network_<HOST>_<TIMESTAMP>.txt`).
- `esxi_network_cli_import_v2.sh`: import interactif/dry-run sur l’ESXi cible.
- `esxi_network_scripts_doc.html`: documentation détaillée (FR).

## Démarrage rapide
1) Sur l’ESXi source (SSH):
```
chmod +x /tmp/esxi_network_cli_export.sh
/tmp/esxi_network_cli_export.sh
# Exemple de sortie: /tmp/esxi_network_ESXI7_20250101_120000.txt
```

2) Récupérer et transférer le fichier d’export:
```
scp root@<ESXI_SOURCE>:/tmp/esxi_network_*.txt ./config.txt
scp ./config.txt root@<ESXI_CIBLE>:/tmp/
```

3) Sur l’ESXi cible (SSH):
```
chmod +x /tmp/esxi_network_cli_import_v2.sh
/tmp/esxi_network_cli_import_v2.sh --dry-run /tmp/config.txt   # Simulation recommandée
/tmp/esxi_network_cli_import_v2.sh /tmp/config.txt            # Application réelle
```

Pendant l’import, le script vous demandera: uplinks (`vmnicX`) à ajouter sur chaque vSwitch, politique de teaming, application d’une Security Policy stricte, création des interfaces VMkernel (nouvelles IP) et la configuration DNS/gateway.

## Bonnes pratiques
- Exécuter d’abord en `--dry-run` et valider les actions proposées.
- Ne pas modifier l’interface de management (le script la protège automatiquement).
- Prévoir un accès console/iDRAC en cas de perte réseau.

## Limitations
- vSwitch distribués (vDS) non supportés.
- vSAN, firewall et autres réglages hors réseau non couverts.
- Le parsing repose sur la sortie `esxcli` (ne pas modifier le format du fichier d’export).

Pour plus de détails, voir `esxi_network_scripts_doc.html`.
