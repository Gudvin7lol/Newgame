import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:zamer_app/models/models.dart';
import 'package:zamer_app/screens/finance_screen.dart';
import 'package:zamer_app/services/budget_service.dart';

void main() {
  test('scheduled payment survives backup, settles once, and reversal offsets it', (){
    final p=MeasureProject.fromJson({'id':'p'});
    final book=ProjectLedger(p);
    book.data['limit']=1000.0;
    book.limits['k']=500.0;
    book.upcoming.add({'name':'Кабель','kind':2,'room':'k','amount':420.5,'date':'2026-12-19'});
    final copy=MeasureProject.fromJson(jsonDecode(jsonEncode(p)));
    final ledger=ProjectLedger(copy);
    final item=ledger.upcoming.single as Map;
    ledger.pay(item,scheduled:true);
    ledger.pay(item,scheduled:true);
    expect(ledger.upcoming,isEmpty);
    expect(copy.costEntries.single.amount,420.5);
    expect(ledger.limits['k'],500);
    BudgetService.voidRecord(copy,copy.costEntries.single.id);
    expect(ledger.room(copy.costEntries.last),'k');
    expect(ledger.kind(copy.costEntries.last),2);
    expect(financeCaption(copy),'Остаток  1 000 ₽');
  });
}
