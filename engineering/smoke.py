from playwright.sync_api import sync_playwright
from pathlib import Path
import shutil
with sync_playwright() as pw:
 b=pw.chromium.launch(executable_path=shutil.which("google-chrome"),args=["--no-sandbox"])
 p=b.new_page(viewport={"width":390,"height":820},has_touch=True)
 errors=[]
 p.on('pageerror',lambda e:errors.append(str(e)))
 p.goto(Path('assets/index.html').resolve().as_uri())
 p.set_default_timeout(4000)
 print(errors)
 p.wait_for_selector('#view > rect')
 p.screenshot(path='plan.png')
 E=p.evaluate
 x,y=E("()=>{let p=new DOMPoint(1300,250).matrixTransform(v.getScreenCTM());return [p.x,p.y]}")
 p.mouse.move(x,y);p.mouse.down();p.mouse.move(x+12,y,steps=6);p.mouse.up()
 assert E('obj().a')>1300
 p.locator('#card .cold').tap()
 p.touchscreen.tap(155,337)
 p.get_by_text("Готово",exact=True).tap()
 p.reload()
 assert E('db.items[0].ports[0].via.length')==1
 p.get_by_text("Приборы",exact=True).tap()
 p.locator('#sheet button.item').nth(1).tap()
 p.get_by_text("Изменить",exact=True).tap()
 p.locator('#axis').fill('1200')
 p.get_by_text('Сохранить',exact=True).tap()
 assert E('obj().a')==1200
 assert not errors,errors
 print('Browser checks passed')
 for i in [3,1,2,0]:
  p.locator('#views button').nth(i).tap()
  p.wait_for_timeout(300)
  p.screenshot(path=f'view{i}.png')
  assert not E("v.innerHTML.includes('NaN')")
 p.locator('#systems button').nth(1).tap()
 E('jump(1,1)')
 p.get_by_text('Профиль',exact=True).tap()
 p.wait_for_timeout(400)
 p.screenshot(path='profile.png')
 E("closeSheet();selectSystem(3);floorForm()")
 p.get_by_text('Разложить',exact=True).tap()
 assert E('coils().length>0')
 p.screenshot(path='floor.png')
 for g in [2,4,5]:
  E(f'selectSystem({g});reset(false);selectSystem({g});add()')
  p.locator('#sheet .item').first.tap()
  assert E('networks().length>0')
 assert not errors,errors
 E('reset(true);navigate(4)')
 p.get_by_text('Соединения и фитинги ›').tap()
 p.locator('#sheet button.item').first.tap()
 p.locator('#elbows').select_option('1')
 p.get_by_text('Применить',exact=True).tap()
 assert E('db.items[0].ports[0].elbows')
 E("closeSheet();selectSystem(5);sourceForm()")
 p.locator('#drz').fill('240')
 p.get_by_text('Применить',exact=True).tap()
 assert E("db.condensate.z===240")
 assert not errors,errors
 E('reset(true);showMode(3);cabForm()')
 p.get_by_text("Авто",exact=True).tap()
 assert E('db.cabs[0].n')==3
 E('assignments()')
 p.locator('#sheet select').first.select_option('1')
 assert E('db.items[0].ports[0].slot')==1
 E('closeSheet();selectSystem(6);showMode(2)')
 for j in range(4):
  E("angle+=1.57;draw()")
  assert not E("v.innerHTML.includes('NaN')")
 assert not errors,errors
