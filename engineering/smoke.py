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
