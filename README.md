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

- macOS 15+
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
- ✅ Photogrammétrie via `PhotogrammetrySession` (photos importées ou images clés de vidéo) avec 4 niveaux de précision : Brouillon, Réduite, Standard, Complète
- ✅ Extraction d'images clés paramétrable : cadence (automatique ou 0,5–4 images/seconde) et nombre maximum d'images (20–600, 240 par défaut)
- ✅ Nettoyage mesh : composantes connexes + débruitage bilatéral + bouchage de trous
- ✅ Extraction des courbes navales par intersection mesh/plan
- ✅ Lissage multi-sections (base commune + lissage le long des stations)
- ✅ Exports DXF, CSV et OBJ + enregistrement du dossier de projet complet (images, USDZ, OBJ, DXF, CSV, métadonnées JSON)
- ✅ UI complète : sidebar avec avancement par étape, aperçu 3D du maillage (RealityView + MeshResource dynamique), plans 2D avec zoom/pan et légende, comparaison avant/après lissage, sélecteur de qualité photogrammétrie
- ⏳ À venir : découpe interactive du mesh, PDF à l'échelle 1:1, développement de tôle, validation manuelle du repère naval (étrave/tableau arrière)

## Notes de conception

- **RealityKit Object Capture** : la session tourne dans une `Task` dédiée et publie ses événements via `AsyncStream` ; le modèle USDZ est converti en `TriangleMesh` via ModelIO.
- **Repère naval** : X = longueur (étrave → tableau arrière), Y = largeur, Z = hauteur.
- **Échelle** : Object Capture ne connaît pas l'échelle réelle ; une étape de calibration (longueur du bateau saisie par l'utilisateur) sera ajoutée pour produire des cotes en mètres.
- **Surfaces réfléchissantes** : les coques vernies génèrent des artefacts ; privilégier jour couvert ou mat diffuse.
