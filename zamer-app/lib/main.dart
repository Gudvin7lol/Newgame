import 'package:flutter/material.dart';

import 'design_system/zamer_master_theme.dart';
import 'screens/production_home_screen.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const ZamerApp());
}

class ZamerApp extends StatelessWidget {
  const ZamerApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Замер',
      theme: ZamerMasterTheme.dark,
      builder: (context,child)=>Actions(actions:{
        EditableTextTapOutsideIntent:CallbackAction<EditableTextTapOutsideIntent>(
          onInvoke:(intent){intent.focusNode.unfocus();return null;}),
      },child:NotificationListener<ScrollStartNotification>(
        onNotification:(n){
          if(n.dragDetails!=null&&n.metrics.axis==Axis.vertical&&
              MediaQuery.viewInsetsOf(context).bottom>0){
            FocusManager.instance.primaryFocus?.unfocus();
          }
          return false;
        },child:child!)),
      home: const ProductionHomeScreen(),
    );
  }
}
