# Phototoplan

Application macOS qui transforme des **photos ou une vidéo d'un bateau** en **plan naval exploitable** (sections, lignes d'eau, longitudinales, tableau de cotes, DXF).

## Pipeline

```
Photos/Vidéo ──▶ Photogrammétrie (RealityKit Object Capture) ──▶ Mesh USDZ
                     │
                     ▼
              Nettoyage mesh (MeshKit) ──▶ Mesh watertight débruité
                     │
                     ▼
        Extraction des courbes (HullGeometry) ──▶ Sections / waterlines / buttocks
                     │
                     ▼
              Lissage multi-sections (Fairing) ──▶ Plan « fair »
                     │
                     ▼
              Export (Export) ──▶ DXF · CSV (tableau de cotes) · OBJ
```

## Structure

| Module | Rôle |
|---|---|
| `Capture` | Import vidéo, extraction d'images clés nettes et variées (netteté de Laplace + détection de doublons) |
| `Photogrammetry` | Wrapper `PhotogrammetrySession` (RealityKit Object Capture) + import USDZ → `TriangleMesh` |
| `MeshKit` | Composantes connexes, débruitage bilatéral (préserve les arêtes vives), remplissage de trous |
| `HullGeometry` | Maillage, intersection mesh/plan, extraction des courbes navales (stations, lignes d'eau, longitudinales) |
| `Fairing` | Douglas-Peucker, ré-échantillonnage, lissage de Laplace, lissage multi-sections (cohérence entre stations) |
| `Export` | DXF ASCII (LWPOLYLINE, une couche par famille), tableau de cotes CSV |
| `PhototoplanApp` | UI SwiftUI : navigation par étapes, RealityView 3D, Canvas 2D des plans |

## Prérequis

- macOS 14+
- Xcode 15+ (outils Swift 5.9)
- Apple Silicon recommandé : Object Capture en qualité `.full` l'exige pour de meilleurs résultats

## Compilation

```bash
swift build
swift test
swift run Phototoplan
```

Pour obtenir un vrai bundle `.app` (icône, Info.plist, distribution), ouvrez `Package.swift` dans Xcode : `File > Open…`, puis ajoutez une cible macOS au projet.

## État actuel (squelette fonctionnel)

- ✅ Pipeline complet câblé de bout en bout
- ✅ Photogrammétrie via `PhotogrammetrySession` (dossier d'images ou vidéo)
- ✅ Photogrammétrie alternative **MicMac v2 (MMVII)** : binaire local ou Docker, import PLY, maillage 2.5D cylindrique
- ✅ Nettoyage mesh : composantes connexes + débruitage bilatéral + bouchage de trous
- ✅ Extraction des courbes navales par intersection mesh/plan
- ✅ Lissage multi-sections (base commune + lissage le long des stations)
- ✅ Exports DXF, CSV et OBJ
- ✅ UI complète : sidebar avec avancement par étape, aperçu 3D du maillage (RealityView + MeshResource dynamique), plans 2D avec zoom/pan et légende, comparaison avant/après lissage, sélecteur de qualité photogrammétrie
- ⏳ À venir : découpe interactive du mesh, PDF à l'échelle 1:1, développement de tôle, validation manuelle du repère naval (étrave/tableau arrière)

## MicMac v2 (MMVII) en alternative

Phototoplan propose deux moteurs de photogrammétrie, sélectionnables à l'étape 2 :

- **RealityKit Object Capture** (par défaut) : intégré à macOS, produit un maillage texturé directement.
- **MicMac v2 (MMVII)** : chaîne open source de l'IGN, exécutée en ligne de commande. MMVII produit un **nuage de points PLY** ; Phototoplan le convertit ensuite automatiquement en maillage 2.5D cylindrique (PCA sur l'axe principal, paramétrisation (t, θ), grille de rayons maximaux par cellule).

### Installation de MMVII

Deux modes d'exécution sont proposés dans l'app :

1. **Docker** (recommandé) : installez Docker Desktop, l'image officielle est tirée automatiquement :
   ```
   ghcr.io/micmac-v2/mmvii
   ```
2. **Binaire local** : compilez MMVII depuis le dépôt [micmac-V2/MMVII](https://github.com/micmac-V2/MMVII) puis indiquez le chemin du binaire `MMVII`.

### Pipeline par défaut

Le pipeline est éditable dans l'UI (motif `{pattern}` remplacé par le motif d'images) :

```
ImageMetadata {pattern}
OriPoseEstimRelAllPairs {pattern}
OriBundleAdj {pattern}
```

Ces commandes sont celles confirmées dans le code source MMVII (`cSpecMMVII_Appli`). Elles produisent un calibrage et une orientation des images avec nuage épares.

### Limites connues

- Le maillage dense n'est pas encore livré dans MMVII (`ExtractFranges` est marqué « still unachieved » dans le source) : la chaîne s'arrête donc au nuage épares, et le maillage 2.5D résultant est **approché** (pertinent pour une coque quasi – cylindrique, moins pour des superstructures complexes).
- Le moteur MicMac émet des journaux de commandes plutôt qu'une progression fine.
- MMVII doit être installé séparément ; rien n'est téléchargé par l'app en dehors de l'image Docker déclarée.

## Notes de conception

- **Deux moteurs derrière une même interface** : le protocole `PhotogrammetryEngine` uniformise RealityKit Object Capture et MicMac v2 (`EngineEvent` commun : progress / log / completedModel / completedPointCloud / failed / finished).
- **RealityKit Object Capture** : la session tourne dans une `Task` dédiée et publie ses événements via `AsyncStream` ; le modèle USDZ est converti en `TriangleMesh` via ModelIO.
- **Repère naval** : X = longueur (étrave → tableau arrière), Y = largeur, Z = hauteur.
- **Échelle** : Object Capture ne connaît pas l'échelle réelle ; une étape de calibration (longueur du bateau saisie par l'utilisateur) sera ajoutée pour produire des cotes en mètres.
- **Surfaces réfléchissantes** : les coques vernies génèrent des artefacts ; privilégier jour couvert ou mat diffuse.
