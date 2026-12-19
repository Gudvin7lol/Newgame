import '../models/models.dart';

/// Generic planning descriptions, not manufacturer products or port schemas.
/// The base point and module enums remain compatible with older projects.
class ElectricalDeviceVariant {
  const ElectricalDeviceVariant(this.id, this.type, this.title,
      {this.module, this.controlChannels});
  final String id, title;
  final ElectricalPointType type;
  final ElectricalModuleType? module;
  final int? controlChannels;

  bool matches(ElectricalPoint point) =>
    point.type == type && (module == null ||
      (point.modules.length == 1 && point.modules.single == module));
}

class ElectricalDeviceCatalog {
  static const variants = <ElectricalDeviceVariant>[
    ElectricalDeviceVariant('socket.standard', ElectricalPointType.socket, 'Обычная розетка', module: ElectricalModuleType.socket220),
    ElectricalDeviceVariant('socket.shutter', ElectricalPointType.socket, 'Розетка со шторками', module: ElectricalModuleType.socket220),
    ElectricalDeviceVariant('socket.cover', ElectricalPointType.socket, 'Розетка с крышкой', module: ElectricalModuleType.socket220),
    ElectricalDeviceVariant('socket.usb', ElectricalPointType.socket, 'Розетка с USB', module: ElectricalModuleType.socket220),
    ElectricalDeviceVariant('switch.one', ElectricalPointType.switchPoint, 'Одноклавишный', module: ElectricalModuleType.switch1, controlChannels:1),
    ElectricalDeviceVariant('switch.two', ElectricalPointType.switchPoint, 'Двухклавишный', module: ElectricalModuleType.switch2, controlChannels:2),
    ElectricalDeviceVariant('switch.three', ElectricalPointType.switchPoint, 'Трёхклавишный', module: ElectricalModuleType.switch1, controlChannels:3),
    ElectricalDeviceVariant('switch.twoWay', ElectricalPointType.switchPoint, 'Проходной одноклавишный', module: ElectricalModuleType.switch1, controlChannels:1),
    ElectricalDeviceVariant('switch.twoWayDouble', ElectricalPointType.switchPoint, 'Проходной двухклавишный', module: ElectricalModuleType.switch2, controlChannels:2),
    ElectricalDeviceVariant('switch.intermediate', ElectricalPointType.switchPoint, 'Перекрёстный', module: ElectricalModuleType.switch1, controlChannels:1),
    ElectricalDeviceVariant('switch.dimmer', ElectricalPointType.switchPoint, 'Диммер', module: ElectricalModuleType.switch1, controlChannels:1),
    ElectricalDeviceVariant('switch.button', ElectricalPointType.switchPoint, 'Кнопка / импульсное управление', module: ElectricalModuleType.switch1, controlChannels:1),
    ElectricalDeviceVariant('light.spot', ElectricalPointType.ceilingLight, 'Точечный светильник'),
    ElectricalDeviceVariant('light.pendant', ElectricalPointType.ceilingLight, 'Подвесной светильник'),
    ElectricalDeviceVariant('light.surface', ElectricalPointType.ceilingLight, 'Накладной светильник'),
    ElectricalDeviceVariant('light.track', ElectricalPointType.ceilingLight, 'Трековый светильник'),
    ElectricalDeviceVariant('light.wall', ElectricalPointType.wallLight, 'Настенное бра'),
    ElectricalDeviceVariant('light.mirror', ElectricalPointType.wallLight, 'Подсветка зеркала'),
    ElectricalDeviceVariant('appliance.oven', ElectricalPointType.appliance, 'Духовой шкаф'),
    ElectricalDeviceVariant('appliance.hob', ElectricalPointType.appliance, 'Варочная панель'),
    ElectricalDeviceVariant('appliance.washer', ElectricalPointType.appliance, 'Стиральная машина'),
    ElectricalDeviceVariant('appliance.dishwasher', ElectricalPointType.appliance, 'Посудомоечная машина'),
    ElectricalDeviceVariant('appliance.ac', ElectricalPointType.appliance, 'Кондиционер'),
    ElectricalDeviceVariant('appliance.boiler', ElectricalPointType.appliance, 'Водонагреватель'),
    ElectricalDeviceVariant('appliance.led', ElectricalPointType.appliance, 'Вывод подсветки'),
    ElectricalDeviceVariant('tv.coax', ElectricalPointType.tvSocket, 'Коаксиальная TV', module: ElectricalModuleType.tv),
    ElectricalDeviceVariant('data.rj45', ElectricalPointType.dataSocket, 'RJ-45', module: ElectricalModuleType.data),
    ElectricalDeviceVariant('box.wall', ElectricalPointType.junctionBox, 'Настенная распредкоробка'),
    ElectricalDeviceVariant('box.ceiling', ElectricalPointType.junctionBox, 'Потолочная распредкоробка'),
    ElectricalDeviceVariant('panel.recessed', ElectricalPointType.panel, 'Встраиваемый щит'),
    ElectricalDeviceVariant('panel.surface', ElectricalPointType.panel, 'Накладной щит'),
  ];

  static ElectricalDeviceVariant? byId(String? id) =>
      variants.where((v)=>v.id==id).firstOrNull;

  static List<ElectricalDeviceVariant> forType(ElectricalPointType type) =>
      variants.where((v)=>v.type==type).toList(growable:false);

  /// No default inferred for old points or unknown catalogue entries.
  static String? title(ElectricalPoint p) {
    final v=byId(p.deviceCatalogId);
    return v!=null && v.matches(p)?v.title:null;
  }
}
