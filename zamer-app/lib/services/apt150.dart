import 'dart:convert';
import '../models/models.dart';
import 'electrical_mechanism_edit.dart';
import 'equipment_placement_service.dart';

/// Furnished copy of the surveyed APT-150 fixture. Independent of user work.
abstract final class Apt150 {
  static const id = 'zamer-apt150-preview';
  static MeasureProject create() {
    final project=MeasureProject.fromJson(jsonDecode(_plan) as Map<String,dynamic>);
    final floor=project.floors.single;
    for(final item in floor.planObjects) {
      if(item.type==PlanObjectType.lighting) {
        EquipmentPlacementService.moveBy(item,floor:floor);
      }
    }
    void connect(int i,String name,String wallId,double mm,int side){
      final wall=floor.walls.firstWhere((w)=>w.id==wallId);
      final a=floor.nodeById(wall.startNodeId)!;
      final b=floor.nodeById(wall.endNodeId)!;
      final t=mm/floor.wallLengthMm(wall);
      final point=ElectricalPoint(
        id:'apt-key-$i',type:ElectricalPointType.switchPoint,
        xMm:a.xMm+(b.xMm-a.xMm)*t,yMm:a.yMm+(b.yMm-a.yMm)*t,
        heightMm:950,wallId:wallId,wallOffsetMm:mm,wallSide:side,
        label:'Выключатель',circuit:'Освещение',modules:[ElectricalModuleType.switch1],
      );
      ElectricalMechanismEdit.initialize(point);
      floor.electricalPoints.add(point);
      floor.lightGroups.add(ElectricalLightGroup(
        id:'apt-room-$i',name:name,pointId:point.id,
        mechanismId:point.mechanismRecords.single.id,channel:1,
        lightIds:['fixture:light$i'],
      ));
    }
    connect(0,'Спальня','w04',3030,-1);
    connect(1,'Детская','w05',2100,-1);
    connect(2,'Кабинет','w06',990,-1);
    connect(3,'Спальня 2','w07',850,-1);
    connect(4,'Прихожая','w07',2820,1);
    connect(5,'Гостиная','w08',4960,1);
    connect(6,'Ванная','w09',500,1);
    connect(7,'Санузел','w10',1400,1);
    connect(8,'Постирочная','w11',1490,1);
    return project;
  }

  static const _plan = r'''{
  "id": "zamer-apt150-preview",
  "name": "Квартира 150 м²",
  "floors": [
    {
      "id": "apt150-1",
      "name": "Этаж 1",
      "defaultHeightMm": 2700,
      "notes": "Контрольный план 150,02 м². Условные модели по габаритам. Без электрики. Подиум обозначен душевой. Зонирование кухни и мозаика не заданы.",
      "nodes": [
        {
          "id": "n00",
          "xMm": -100,
          "yMm": -100
        },
        {
          "id": "n01",
          "xMm": 4060,
          "yMm": -100
        },
        {
          "id": "n02",
          "xMm": 7780,
          "yMm": -100
        },
        {
          "id": "n03",
          "xMm": 10900,
          "yMm": -100
        },
        {
          "id": "n04",
          "xMm": 15260,
          "yMm": -100
        },
        {
          "id": "n05",
          "xMm": -100,
          "yMm": 4360
        },
        {
          "id": "n06",
          "xMm": 4060,
          "yMm": 4360
        },
        {
          "id": "n07",
          "xMm": 7780,
          "yMm": 4360
        },
        {
          "id": "n08",
          "xMm": 10900,
          "yMm": 4360
        },
        {
          "id": "n09",
          "xMm": 15260,
          "yMm": 4360
        },
        {
          "id": "n10",
          "xMm": -100,
          "yMm": 5980
        },
        {
          "id": "n11",
          "xMm": 7780,
          "yMm": 5980
        },
        {
          "id": "n12",
          "xMm": 10900,
          "yMm": 5980
        },
        {
          "id": "n13",
          "xMm": 13420,
          "yMm": 5980
        },
        {
          "id": "n14",
          "xMm": 15260,
          "yMm": 5980
        },
        {
          "id": "n15",
          "xMm": -100,
          "yMm": 10440
        },
        {
          "id": "n16",
          "xMm": 7780,
          "yMm": 10440
        },
        {
          "id": "n17",
          "xMm": 10900,
          "yMm": 10440
        },
        {
          "id": "n18",
          "xMm": 13420,
          "yMm": 10440
        },
        {
          "id": "n19",
          "xMm": 15260,
          "yMm": 10440
        }
      ],
      "walls": [
        {
          "id": "w00",
          "startNodeId": "n00",
          "endNodeId": "n01",
          "type": "exterior",
          "material": "gasBlock",
          "thicknessMm": 200,
          "openings": [
            {
              "id": "W01",
              "type": "window",
              "widthMm": 1500,
              "heightMm": 1500,
              "sillHeightMm": 900,
              "offsetFromStartMm": 1100,
              "doorSwing": "leftIn",
              "construction": "single",
              "openingModelId": "zm_w01",
              "panes": 2
            }
          ]
        },
        {
          "id": "w01",
          "startNodeId": "n01",
          "endNodeId": "n02",
          "type": "exterior",
          "material": "gasBlock",
          "thicknessMm": 200,
          "openings": [
            {
              "id": "W02",
              "type": "window",
              "widthMm": 1500,
              "heightMm": 1500,
              "sillHeightMm": 900,
              "offsetFromStartMm": 640,
              "doorSwing": "leftIn",
              "construction": "single",
              "openingModelId": "zm_w01",
              "panes": 2
            }
          ]
        },
        {
          "id": "w02",
          "startNodeId": "n02",
          "endNodeId": "n03",
          "type": "exterior",
          "material": "gasBlock",
          "thicknessMm": 200,
          "openings": [
            {
              "id": "W03",
              "type": "window",
              "widthMm": 1400,
              "heightMm": 1500,
              "sillHeightMm": 900,
              "offsetFromStartMm": 620,
              "doorSwing": "leftIn",
              "construction": "single",
              "openingModelId": "zm_w01",
              "panes": 2
            }
          ]
        },
        {
          "id": "w03",
          "startNodeId": "n03",
          "endNodeId": "n04",
          "type": "exterior",
          "material": "gasBlock",
          "thicknessMm": 200,
          "openings": [
            {
              "id": "W04",
              "type": "window",
              "widthMm": 1800,
              "heightMm": 1500,
              "sillHeightMm": 900,
              "offsetFromStartMm": 1100,
              "doorSwing": "leftIn",
              "construction": "single",
              "openingModelId": "zm_w01-3",
              "panes": 3
            }
          ]
        },
        {
          "id": "w04",
          "startNodeId": "n05",
          "endNodeId": "n06",
          "type": "partition",
          "material": "drywall",
          "thicknessMm": 120,
          "openings": [
            {
              "id": "D01",
              "type": "door",
              "widthMm": 800,
              "heightMm": 2100,
              "sillHeightMm": 0,
              "offsetFromStartMm": 3300,
              "doorSwing": "rightOut",
              "construction": "single",
              "openingModelId": "zm_d01"
            }
          ]
        },
        {
          "id": "w05",
          "startNodeId": "n06",
          "endNodeId": "n07",
          "type": "partition",
          "material": "drywall",
          "thicknessMm": 120,
          "openings": [
            {
              "id": "D02",
              "type": "door",
              "widthMm": 900,
              "heightMm": 2100,
              "sillHeightMm": 0,
              "offsetFromStartMm": 2340,
              "doorSwing": "leftOut",
              "construction": "concealed",
              "openingModelId": "zm_d02"
            }
          ]
        },
        {
          "id": "w06",
          "startNodeId": "n07",
          "endNodeId": "n08",
          "type": "partition",
          "material": "drywall",
          "thicknessMm": 120,
          "openings": [
            {
              "id": "D03",
              "type": "door",
              "widthMm": 900,
              "heightMm": 2100,
              "sillHeightMm": 0,
              "offsetFromStartMm": 1220,
              "doorSwing": "leftOut",
              "construction": "single",
              "openingModelId": "zm_d01"
            }
          ]
        },
        {
          "id": "w07",
          "startNodeId": "n08",
          "endNodeId": "n09",
          "type": "partition",
          "material": "drywall",
          "thicknessMm": 120,
          "openings": [
            {
              "id": "D04",
              "type": "door",
              "widthMm": 900,
              "heightMm": 2100,
              "sillHeightMm": 0,
              "offsetFromStartMm": 1100,
              "doorSwing": "leftOut",
              "construction": "single",
              "openingModelId": "zm_d01"
            }
          ]
        },
        {
          "id": "w08",
          "startNodeId": "n10",
          "endNodeId": "n11",
          "type": "partition",
          "material": "drywall",
          "thicknessMm": 120,
          "openings": [
            {
              "id": "D05",
              "type": "door",
              "widthMm": 1600,
              "heightMm": 2100,
              "sillHeightMm": 0,
              "offsetFromStartMm": 5200,
              "doorSwing": "leftIn",
              "construction": "pair",
              "openingModelId": "zm_d04"
            }
          ]
        },
        {
          "id": "w09",
          "startNodeId": "n11",
          "endNodeId": "n12",
          "type": "partition",
          "material": "drywall",
          "thicknessMm": 120,
          "openings": [
            {
              "id": "D06",
              "type": "door",
              "widthMm": 900,
              "heightMm": 2100,
              "sillHeightMm": 0,
              "offsetFromStartMm": 720,
              "doorSwing": "leftIn",
              "construction": "single",
              "openingModelId": "zm_d01"
            }
          ]
        },
        {
          "id": "w10",
          "startNodeId": "n12",
          "endNodeId": "n13",
          "type": "partition",
          "material": "drywall",
          "thicknessMm": 120,
          "openings": [
            {
              "id": "D07",
              "type": "door",
              "widthMm": 800,
              "heightMm": 2100,
              "sillHeightMm": 0,
              "offsetFromStartMm": 300,
              "doorSwing": "leftIn",
              "construction": "single",
              "openingModelId": "zm_d01"
            }
          ]
        },
        {
          "id": "w11",
          "startNodeId": "n13",
          "endNodeId": "n14",
          "type": "partition",
          "material": "drywall",
          "thicknessMm": 120,
          "openings": [
            {
              "id": "D08",
              "type": "door",
              "widthMm": 800,
              "heightMm": 2100,
              "sillHeightMm": 0,
              "offsetFromStartMm": 480,
              "doorSwing": "leftIn",
              "construction": "single",
              "openingModelId": "zm_d01"
            }
          ]
        },
        {
          "id": "w12",
          "startNodeId": "n15",
          "endNodeId": "n16",
          "type": "exterior",
          "material": "gasBlock",
          "thicknessMm": 200,
          "openings": [
            {
              "id": "W05",
              "type": "window",
              "widthMm": 1800,
              "heightMm": 1500,
              "sillHeightMm": 900,
              "offsetFromStartMm": 800,
              "doorSwing": "leftIn",
              "construction": "single",
              "openingModelId": "zm_w01-3",
              "panes": 3
            },
            {
              "id": "W06",
              "type": "window",
              "widthMm": 1800,
              "heightMm": 1500,
              "sillHeightMm": 900,
              "offsetFromStartMm": 4400,
              "doorSwing": "leftIn",
              "construction": "single",
              "openingModelId": "zm_w01-3",
              "panes": 3
            }
          ]
        },
        {
          "id": "w13",
          "startNodeId": "n16",
          "endNodeId": "n17",
          "type": "exterior",
          "material": "gasBlock",
          "thicknessMm": 200,
          "openings": [
            {
              "id": "W07",
              "type": "window",
              "widthMm": 950,
              "heightMm": 900,
              "sillHeightMm": 1500,
              "offsetFromStartMm": 1820,
              "doorSwing": "leftIn",
              "construction": "single",
              "openingModelId": "zm_w03",
              "panes": 1
            }
          ]
        },
        {
          "id": "w14",
          "startNodeId": "n17",
          "endNodeId": "n18",
          "type": "exterior",
          "material": "gasBlock",
          "thicknessMm": 200,
          "openings": [
            {
              "id": "W08",
              "type": "window",
              "widthMm": 900,
              "heightMm": 900,
              "sillHeightMm": 1500,
              "offsetFromStartMm": 700,
              "doorSwing": "leftIn",
              "construction": "single",
              "openingModelId": "zm_w03",
              "panes": 1
            }
          ]
        },
        {
          "id": "w15",
          "startNodeId": "n18",
          "endNodeId": "n19",
          "type": "exterior",
          "material": "gasBlock",
          "thicknessMm": 200,
          "openings": [
            {
              "id": "W09",
              "type": "window",
              "widthMm": 900,
              "heightMm": 900,
              "sillHeightMm": 1500,
              "offsetFromStartMm": 380,
              "doorSwing": "leftIn",
              "construction": "single",
              "openingModelId": "zm_w03",
              "panes": 1
            }
          ]
        },
        {
          "id": "w16",
          "startNodeId": "n00",
          "endNodeId": "n05",
          "type": "exterior",
          "material": "gasBlock",
          "thicknessMm": 200,
          "openings": []
        },
        {
          "id": "w17",
          "startNodeId": "n01",
          "endNodeId": "n06",
          "type": "partition",
          "material": "drywall",
          "thicknessMm": 120,
          "openings": []
        },
        {
          "id": "w18",
          "startNodeId": "n02",
          "endNodeId": "n07",
          "type": "partition",
          "material": "drywall",
          "thicknessMm": 120,
          "openings": []
        },
        {
          "id": "w19",
          "startNodeId": "n03",
          "endNodeId": "n08",
          "type": "partition",
          "material": "drywall",
          "thicknessMm": 120,
          "openings": []
        },
        {
          "id": "w20",
          "startNodeId": "n04",
          "endNodeId": "n09",
          "type": "exterior",
          "material": "gasBlock",
          "thicknessMm": 200,
          "openings": []
        },
        {
          "id": "w21",
          "startNodeId": "n05",
          "endNodeId": "n10",
          "type": "exterior",
          "material": "gasBlock",
          "thicknessMm": 200,
          "openings": []
        },
        {
          "id": "w22",
          "startNodeId": "n09",
          "endNodeId": "n14",
          "type": "exterior",
          "material": "gasBlock",
          "thicknessMm": 200,
          "openings": [
            {
              "id": "D09",
              "type": "door",
              "widthMm": 1000,
              "heightMm": 2100,
              "sillHeightMm": 0,
              "offsetFromStartMm": 240,
              "doorSwing": "leftIn",
              "construction": "single",
              "openingModelId": "zm_d05"
            }
          ]
        },
        {
          "id": "w23",
          "startNodeId": "n10",
          "endNodeId": "n15",
          "type": "exterior",
          "material": "gasBlock",
          "thicknessMm": 200,
          "openings": []
        },
        {
          "id": "w24",
          "startNodeId": "n11",
          "endNodeId": "n16",
          "type": "partition",
          "material": "drywall",
          "thicknessMm": 120,
          "openings": []
        },
        {
          "id": "w25",
          "startNodeId": "n12",
          "endNodeId": "n17",
          "type": "partition",
          "material": "drywall",
          "thicknessMm": 120,
          "openings": []
        },
        {
          "id": "w26",
          "startNodeId": "n13",
          "endNodeId": "n18",
          "type": "partition",
          "material": "drywall",
          "thicknessMm": 120,
          "openings": []
        },
        {
          "id": "w27",
          "startNodeId": "n14",
          "endNodeId": "n19",
          "type": "exterior",
          "material": "gasBlock",
          "thicknessMm": 200,
          "openings": []
        }
      ],
      "roomMetas": [
        {
          "id": "R01",
          "faceKey": "w00|w04|w16|w17",
          "name": "Спальня",
          "centroidX": 2000.0,
          "centroidY": 2150.0,
          "ceilingHeightMm": 2700,
          "materials": {
            "floorMode": "laminate",
            "floorTile": false,
            "floorMaterialId": "oak-natural",
            "tileWidthMm": 600,
            "tileHeightMm": 600,
            "wallTile": false,
            "wallTileWidthMm": 600,
            "wallTileHeightMm": 300,
            "laminatePattern": "straight"
          }
        },
        {
          "id": "R02",
          "faceKey": "w01|w05|w17|w18",
          "name": "Детская",
          "centroidX": 5920.0,
          "centroidY": 2150.0,
          "ceilingHeightMm": 2700,
          "materials": {
            "floorMode": "laminate",
            "floorTile": false,
            "floorMaterialId": "oak-natural",
            "tileWidthMm": 600,
            "tileHeightMm": 600,
            "wallTile": false,
            "wallTileWidthMm": 600,
            "wallTileHeightMm": 300,
            "laminatePattern": "straight"
          }
        },
        {
          "id": "R03",
          "faceKey": "w02|w06|w18|w19",
          "name": "Кабинет",
          "centroidX": 9340.0,
          "centroidY": 2150.0,
          "ceilingHeightMm": 2700,
          "materials": {
            "floorMode": "laminate",
            "floorTile": false,
            "floorMaterialId": "oak-natural",
            "tileWidthMm": 600,
            "tileHeightMm": 600,
            "wallTile": false,
            "wallTileWidthMm": 600,
            "wallTileHeightMm": 300,
            "laminatePattern": "straight"
          }
        },
        {
          "id": "R04",
          "faceKey": "w03|w07|w19|w20",
          "name": "Мастер-спальня",
          "centroidX": 13060.0,
          "centroidY": 2150.0,
          "ceilingHeightMm": 2700,
          "materials": {
            "floorMode": "laminate",
            "floorTile": false,
            "floorMaterialId": "oak-natural",
            "tileWidthMm": 600,
            "tileHeightMm": 600,
            "wallTile": false,
            "wallTileWidthMm": 600,
            "wallTileHeightMm": 300,
            "laminatePattern": "straight"
          }
        },
        {
          "id": "R05",
          "faceKey": "w04|w05|w06|w07|w08|w09|w10|w11|w21|w22",
          "name": "Коридор",
          "centroidX": 7580.0,
          "centroidY": 5170.0,
          "ceilingHeightMm": 2700,
          "materials": {
            "floorMode": "tile",
            "floorTile": true,
            "floorMaterialId": "tile-travertine",
            "tileWidthMm": 600,
            "tileHeightMm": 600,
            "wallTile": false,
            "wallTileWidthMm": 600,
            "wallTileHeightMm": 300,
            "laminatePattern": "straight"
          }
        },
        {
          "id": "R06",
          "faceKey": "w08|w12|w23|w24",
          "name": "Кухня-гостиная",
          "centroidX": 3860.0,
          "centroidY": 8190.0,
          "ceilingHeightMm": 2700,
          "materials": {
            "floorMode": "laminate",
            "floorTile": false,
            "floorMaterialId": "oak-natural",
            "tileWidthMm": 600,
            "tileHeightMm": 600,
            "wallTile": false,
            "wallTileWidthMm": 600,
            "wallTileHeightMm": 300,
            "laminatePattern": "herringbone"
          }
        },
        {
          "id": "R07",
          "faceKey": "w09|w13|w24|w25",
          "name": "Санузел",
          "centroidX": 9340.0,
          "centroidY": 8190.0,
          "ceilingHeightMm": 2700,
          "materials": {
            "floorMode": "tile",
            "floorTile": true,
            "floorMaterialId": "tile-light-stone",
            "tileWidthMm": 600,
            "tileHeightMm": 1200,
            "wallTile": true,
            "wallTileWidthMm": 600,
            "wallTileHeightMm": 1200,
            "laminatePattern": "straight"
          }
        },
        {
          "id": "R08",
          "faceKey": "w10|w14|w25|w26",
          "name": "Гостевой санузел",
          "centroidX": 12160.0,
          "centroidY": 8190.0,
          "ceilingHeightMm": 2700,
          "materials": {
            "floorMode": "tile",
            "floorTile": true,
            "floorMaterialId": "tile-terrazzo",
            "tileWidthMm": 600,
            "tileHeightMm": 600,
            "wallTile": true,
            "wallTileWidthMm": 600,
            "wallTileHeightMm": 300,
            "laminatePattern": "straight"
          }
        },
        {
          "id": "R09",
          "faceKey": "w11|w15|w26|w27",
          "name": "Гардеробная / прачечная",
          "centroidX": 14320.0,
          "centroidY": 8190.0,
          "ceilingHeightMm": 2700,
          "materials": {
            "floorMode": "tile",
            "floorTile": true,
            "floorMaterialId": "tile-concrete",
            "tileWidthMm": 600,
            "tileHeightMm": 600,
            "wallTile": false,
            "wallTileWidthMm": 600,
            "wallTileHeightMm": 300,
            "laminatePattern": "straight"
          }
        }
      ],
      "planObjects": [
        {
          "id": "F01",
          "label": "Кровать 1600×2000",
          "type": "furniture",
          "catalogId": "zm_l02",
          "xMm": 2000.0,
          "yMm": 1650.0,
          "widthMm": 1600,
          "depthMm": 2000,
          "heightMm": 1055
        },
        {
          "id": "F02",
          "label": "Тумба",
          "type": "furniture",
          "catalogId": "zm_l07",
          "xMm": 850.0,
          "yMm": 925.0,
          "widthMm": 400,
          "depthMm": 450,
          "heightMm": 500
        },
        {
          "id": "F03",
          "label": "Тумба",
          "type": "furniture",
          "catalogId": "zm_l07",
          "xMm": 3150.0,
          "yMm": 925.0,
          "widthMm": 400,
          "depthMm": 450,
          "heightMm": 500
        },
        {
          "id": "F04",
          "label": "Шкаф до потолка",
          "type": "furniture",
          "catalogId": "zm_l03",
          "xMm": 310.0,
          "yMm": 3550.0,
          "widthMm": 1300,
          "depthMm": 620,
          "heightMm": 2700,
          "rotationDeg": -90
        },
        {
          "id": "F05",
          "label": "Комод",
          "type": "furniture",
          "catalogId": "zm_l14",
          "xMm": 3050.0,
          "yMm": 3500.0,
          "widthMm": 900,
          "depthMm": 400,
          "heightMm": 850,
          "rotationDeg": 180
        },
        {
          "id": "F06",
          "label": "Кровать",
          "type": "furniture",
          "catalogId": "zm_l17",
          "xMm": 5000.0,
          "yMm": 1500.0,
          "widthMm": 1100,
          "depthMm": 2000,
          "heightMm": 820
        },
        {
          "id": "F07",
          "label": "Письменный стол",
          "type": "furniture",
          "catalogId": "zm_l10",
          "xMm": 6675.0,
          "yMm": 825.0,
          "widthMm": 1350,
          "depthMm": 650,
          "heightMm": 750
        },
        {
          "id": "F08",
          "label": "Стул",
          "type": "furniture",
          "catalogId": "zm_l05",
          "xMm": 6660.0,
          "yMm": 1510.0,
          "widthMm": 520,
          "depthMm": 520,
          "heightMm": 900
        },
        {
          "id": "F09",
          "label": "Шкаф",
          "type": "furniture",
          "catalogId": "zm_l03",
          "xMm": 4500.0,
          "yMm": 3450.0,
          "widthMm": 1300,
          "depthMm": 600,
          "heightMm": 2400,
          "rotationDeg": -90
        },
        {
          "id": "F10",
          "label": "Стеллаж",
          "type": "furniture",
          "catalogId": "zm_l28",
          "xMm": 7175.0,
          "yMm": 2600.0,
          "widthMm": 850,
          "depthMm": 400,
          "heightMm": 1700
        },
        {
          "id": "F11",
          "label": "Стол",
          "type": "furniture",
          "catalogId": "zm_l10",
          "xMm": 8840.0,
          "yMm": 750.0,
          "widthMm": 1600,
          "depthMm": 700,
          "heightMm": 750
        },
        {
          "id": "F12",
          "label": "Кресло",
          "type": "furniture",
          "catalogId": "zm_l22",
          "xMm": 8950.0,
          "yMm": 1500.0,
          "widthMm": 600,
          "depthMm": 600,
          "heightMm": 1000
        },
        {
          "id": "F13",
          "label": "Книжный шкаф",
          "type": "furniture",
          "catalogId": "zm_l23",
          "xMm": 10565.0,
          "yMm": 1325.0,
          "widthMm": 1750,
          "depthMm": 450,
          "heightMm": 2500,
          "rotationDeg": 90
        },
        {
          "id": "F14",
          "label": "Диван",
          "type": "furniture",
          "catalogId": "zm_l18",
          "xMm": 8440.0,
          "yMm": 3450.0,
          "widthMm": 1400,
          "depthMm": 800,
          "heightMm": 800,
          "rotationDeg": -90
        },
        {
          "id": "F15",
          "label": "Столик",
          "type": "furniture",
          "catalogId": "zm_l12",
          "xMm": 9375.0,
          "yMm": 3025.0,
          "widthMm": 650,
          "depthMm": 650,
          "heightMm": 500
        },
        {
          "id": "F16",
          "label": "Кровать 1800×2000",
          "type": "furniture",
          "catalogId": "zm_l02",
          "xMm": 13050.0,
          "yMm": 1550.0,
          "widthMm": 1800,
          "depthMm": 2000,
          "heightMm": 1055
        },
        {
          "id": "F17",
          "label": "Тумба",
          "type": "furniture",
          "catalogId": "zm_l07",
          "xMm": 11775.0,
          "yMm": 825.0,
          "widthMm": 450,
          "depthMm": 450,
          "heightMm": 500
        },
        {
          "id": "F18",
          "label": "Тумба",
          "type": "furniture",
          "catalogId": "zm_l07",
          "xMm": 14325.0,
          "yMm": 825.0,
          "widthMm": 450,
          "depthMm": 450,
          "heightMm": 500
        },
        {
          "id": "F19",
          "label": "Шкаф до потолка",
          "type": "furniture",
          "catalogId": "zm_l03",
          "xMm": 14800.0,
          "yMm": 3200.0,
          "widthMm": 1800,
          "depthMm": 600,
          "heightMm": 2700,
          "rotationDeg": 90
        },
        {
          "id": "F20",
          "label": "Комод",
          "type": "furniture",
          "catalogId": "zm_l14",
          "xMm": 11535.0,
          "yMm": 3210.0,
          "widthMm": 950,
          "depthMm": 420,
          "heightMm": 850,
          "rotationDeg": 180
        },
        {
          "id": "F21",
          "label": "Консоль",
          "type": "furniture",
          "catalogId": "zm_l08",
          "xMm": 550.0,
          "yMm": 4645.0,
          "widthMm": 900,
          "depthMm": 350,
          "heightMm": 900
        },
        {
          "id": "F22",
          "label": "Банкетка",
          "type": "furniture",
          "catalogId": "zm_l19",
          "xMm": 1700.0,
          "yMm": 5645.0,
          "widthMm": 1200,
          "depthMm": 350,
          "heightMm": 450,
          "rotationDeg": 180
        },
        {
          "id": "F23",
          "label": "Шкаф для обуви",
          "type": "furniture",
          "catalogId": "zm_l14",
          "xMm": 13750.0,
          "yMm": 4645.0,
          "widthMm": 1100,
          "depthMm": 350,
          "heightMm": 1100
        },
        {
          "id": "F24",
          "label": "Прямой диван",
          "type": "furniture",
          "catalogId": "zm_l06",
          "xMm": 1800.0,
          "yMm": 7150.0,
          "widthMm": 2800,
          "depthMm": 900,
          "heightMm": 900
        },
        {
          "id": "F25",
          "label": "Журнальный стол",
          "type": "furniture",
          "catalogId": "zm_l12",
          "xMm": 1950.0,
          "yMm": 8350.0,
          "widthMm": 1000,
          "depthMm": 700,
          "heightMm": 420
        },
        {
          "id": "F26",
          "label": "ТВ-тумба",
          "type": "furniture",
          "catalogId": "zm_l08",
          "xMm": 1600.0,
          "yMm": 9900.0,
          "widthMm": 2500,
          "depthMm": 400,
          "heightMm": 500,
          "rotationDeg": 180
        },
        {
          "id": "F27",
          "label": "Кухонный гарнитур",
          "type": "furniture",
          "catalogId": "zm_k01",
          "xMm": 7320,
          "yMm": 7410,
          "widthMm": 800,
          "depthMm": 622,
          "heightMm": 900,
          "rotationDeg": 90
        },
        {
          "id": "F28",
          "label": "Остров",
          "type": "furniture",
          "catalogId": "zm_k10",
          "xMm": 5425.0,
          "yMm": 8260.0,
          "widthMm": 1650,
          "depthMm": 880,
          "heightMm": 900
        },
        {
          "id": "F29",
          "label": "Стол обеденный",
          "type": "furniture",
          "catalogId": "zm_l04",
          "xMm": 4800.0,
          "yMm": 9610.0,
          "widthMm": 1800,
          "depthMm": 900,
          "heightMm": 750
        },
        {
          "id": "F30",
          "label": "Стул",
          "type": "furniture",
          "catalogId": "zm_l05",
          "xMm": 4290.0,
          "yMm": 8925.0,
          "widthMm": 480,
          "depthMm": 450,
          "heightMm": 900,
          "rotationDeg": 180
        },
        {
          "id": "F31",
          "label": "Стул",
          "type": "furniture",
          "catalogId": "zm_l05",
          "xMm": 5440.0,
          "yMm": 8925.0,
          "widthMm": 480,
          "depthMm": 450,
          "heightMm": 900,
          "rotationDeg": 180
        },
        {
          "id": "F32",
          "label": "Стул",
          "type": "furniture",
          "catalogId": "zm_l05",
          "xMm": 3575.0,
          "yMm": 9610.0,
          "widthMm": 450,
          "depthMm": 480,
          "heightMm": 900,
          "rotationDeg": 90
        },
        {
          "id": "F33",
          "label": "Стул",
          "type": "furniture",
          "catalogId": "zm_l05",
          "xMm": 6035.0,
          "yMm": 9610.0,
          "widthMm": 450,
          "depthMm": 480,
          "heightMm": 900,
          "rotationDeg": -90
        },
        {
          "id": "F34",
          "label": "Душевой подиум 1200×1400",
          "type": "sanitary",
          "catalogId": "zm_b05",
          "xMm": 8540.0,
          "yMm": 9440.0,
          "widthMm": 1200,
          "depthMm": 1400,
          "heightMm": 2175
        },
        {
          "id": "F35",
          "label": "Тумба с раковиной",
          "type": "sanitary",
          "catalogId": "zm_b02",
          "xMm": 8225.0,
          "yMm": 6850.0,
          "widthMm": 1500,
          "depthMm": 570,
          "heightMm": 850,
          "rotationDeg": -90
        },
        {
          "id": "F36",
          "label": "Унитаз",
          "type": "sanitary",
          "catalogId": "zm_b12",
          "xMm": 10370.0,
          "yMm": 7000.0,
          "widthMm": 440,
          "depthMm": 700,
          "heightMm": 420,
          "rotationDeg": 180
        },
        {
          "id": "F37",
          "label": "Ванна",
          "type": "sanitary",
          "catalogId": "zm_b10",
          "xMm": 10165.0,
          "yMm": 9280.0,
          "widthMm": 850,
          "depthMm": 1800,
          "heightMm": 600
        },
        {
          "id": "F38",
          "label": "Пенал",
          "type": "furniture",
          "catalogId": "zm_l03",
          "xMm": 10525.0,
          "yMm": 7835.0,
          "widthMm": 650,
          "depthMm": 450,
          "heightMm": 2100,
          "rotationDeg": 90
        },
        {
          "id": "F39",
          "label": "Тумба с раковиной",
          "type": "sanitary",
          "catalogId": "zm_b02",
          "xMm": 11335.0,
          "yMm": 7525.0,
          "widthMm": 1150,
          "depthMm": 550,
          "heightMm": 850,
          "rotationDeg": -90
        },
        {
          "id": "F40",
          "label": "Унитаз",
          "type": "sanitary",
          "catalogId": "zm_b12",
          "xMm": 12930.0,
          "yMm": 7350.0,
          "widthMm": 460,
          "depthMm": 700,
          "heightMm": 420,
          "rotationDeg": 180
        },
        {
          "id": "F41",
          "label": "Душевая",
          "type": "sanitary",
          "catalogId": "zm_b05",
          "xMm": 11710.0,
          "yMm": 9520.0,
          "widthMm": 1300,
          "depthMm": 1300,
          "heightMm": 2175
        },
        {
          "id": "F42",
          "label": "Пенал",
          "type": "furniture",
          "catalogId": "zm_l03",
          "xMm": 13025.0,
          "yMm": 9600.0,
          "widthMm": 1100,
          "depthMm": 450,
          "heightMm": 2200,
          "rotationDeg": 90
        },
        {
          "id": "F43",
          "label": "Стиральная машина",
          "type": "furniture",
          "catalogId": "zm_b04",
          "xMm": 13830.0,
          "yMm": 6775.0,
          "widthMm": 620,
          "depthMm": 650,
          "heightMm": 850,
          "rotationDeg": -90
        },
        {
          "id": "F44",
          "label": "Сушильная машина",
          "type": "furniture",
          "catalogId": "zm_b07",
          "xMm": 13830.0,
          "yMm": 7575.0,
          "widthMm": 620,
          "depthMm": 650,
          "heightMm": 850,
          "rotationDeg": -90
        },
        {
          "id": "F45",
          "label": "Шкаф до потолка",
          "type": "furniture",
          "catalogId": "zm_l03",
          "xMm": 14800.0,
          "yMm": 8800.0,
          "widthMm": 2100,
          "depthMm": 600,
          "heightMm": 2700,
          "rotationDeg": 90
        },
        {
          "id": "F46",
          "label": "Полка",
          "type": "furniture",
          "catalogId": "zm_l28",
          "xMm": 13930.0,
          "yMm": 9825.0,
          "widthMm": 820,
          "depthMm": 650,
          "heightMm": 1800
        },
        {
          "id": "mat",
          "label": "Ковёр",
          "catalogId": "zm_dec03",
          "xMm": 1790,
          "yMm": 3280,
          "rotationDeg": 90,
          "widthMm": 1590,
          "heightMm": 11,
          "depthMm": 2382,
          "type": "furniture",
          "elevationMm": 0
        },
        {
          "id": "kit0",
          "label": "Холодильник",
          "catalogId": "zm_k05",
          "xMm": 7320,
          "yMm": 6590,
          "rotationDeg": 90,
          "widthMm": 600,
          "heightMm": 2000,
          "depthMm": 653,
          "type": "furniture",
          "elevationMm": 0
        },
        {
          "id": "kit1",
          "label": "Тумба с мойкой",
          "catalogId": "zm_k02",
          "xMm": 7320,
          "yMm": 8210,
          "rotationDeg": 90,
          "widthMm": 800,
          "heightMm": 1265,
          "depthMm": 622,
          "type": "furniture",
          "elevationMm": 0
        },
        {
          "id": "kit2",
          "label": "Духовка и панель",
          "catalogId": "zm_k03",
          "xMm": 7320,
          "yMm": 8910,
          "rotationDeg": 90,
          "widthMm": 600,
          "heightMm": 906,
          "depthMm": 631,
          "type": "furniture",
          "elevationMm": 0
        },
        {
          "id": "kit3",
          "label": "Посудомойка 600",
          "catalogId": "zm_k07",
          "xMm": 7320,
          "yMm": 9510,
          "rotationDeg": 90,
          "widthMm": 600,
          "heightMm": 900,
          "depthMm": 606,
          "type": "furniture",
          "elevationMm": 0
        },
        {
          "id": "light0",
          "label": "Спот",
          "catalogId": "zm_lt03",
          "xMm": 2000,
          "yMm": 2350,
          "rotationDeg": 0,
          "widthMm": 113,
          "heightMm": 150,
          "depthMm": 98,
          "type": "lighting",
          "elevationMm": 2550
        },
        {
          "id": "light1",
          "label": "Спот",
          "catalogId": "zm_lt03",
          "xMm": 5910,
          "yMm": 2130,
          "rotationDeg": 0,
          "widthMm": 113,
          "heightMm": 150,
          "depthMm": 98,
          "type": "lighting",
          "elevationMm": 2550
        },
        {
          "id": "light2",
          "label": "Спот",
          "catalogId": "zm_lt03",
          "xMm": 9380,
          "yMm": 2160,
          "rotationDeg": 0,
          "widthMm": 113,
          "heightMm": 150,
          "depthMm": 98,
          "type": "lighting",
          "elevationMm": 2550
        },
        {
          "id": "light3",
          "label": "Спот",
          "catalogId": "zm_lt03",
          "xMm": 13100,
          "yMm": 2100,
          "rotationDeg": 0,
          "widthMm": 113,
          "heightMm": 150,
          "depthMm": 98,
          "type": "lighting",
          "elevationMm": 2550
        },
        {
          "id": "light4",
          "label": "Спот",
          "catalogId": "zm_lt03",
          "xMm": 7570,
          "yMm": 5110,
          "rotationDeg": 0,
          "widthMm": 113,
          "heightMm": 150,
          "depthMm": 98,
          "type": "lighting",
          "elevationMm": 2550
        },
        {
          "id": "light5",
          "label": "Трековый светильник",
          "catalogId": "zm_lt04",
          "xMm": 4100,
          "yMm": 8150,
          "rotationDeg": 0,
          "widthMm": 1200,
          "heightMm": 210,
          "depthMm": 92,
          "type": "lighting",
          "elevationMm": 2490
        },
        {
          "id": "light6",
          "label": "Спот",
          "catalogId": "zm_lt03",
          "xMm": 9380,
          "yMm": 8100,
          "rotationDeg": 0,
          "widthMm": 113,
          "heightMm": 150,
          "depthMm": 98,
          "type": "lighting",
          "elevationMm": 2550
        },
        {
          "id": "light7",
          "label": "Спот",
          "catalogId": "zm_lt03",
          "xMm": 12100,
          "yMm": 8110,
          "rotationDeg": 0,
          "widthMm": 113,
          "heightMm": 150,
          "depthMm": 98,
          "type": "lighting",
          "elevationMm": 2550
        },
        {
          "id": "light8",
          "label": "Спот",
          "catalogId": "zm_lt03",
          "xMm": 14320,
          "yMm": 8080,
          "rotationDeg": 0,
          "widthMm": 113,
          "heightMm": 150,
          "depthMm": 98,
          "type": "lighting",
          "elevationMm": 2550
        }
      ]
    }
  ]
}''';
}
