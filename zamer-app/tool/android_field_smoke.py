"""Install and exercise the just-built field APK on a clean emulator."""
from pathlib import Path
import os
import re
import subprocess
import time
import xml.etree.ElementTree as ET
from android_field_diagnostics import FieldEvidence

PKG = os.environ.get("ZAMER_TEST_PACKAGE", "ru.zamer.zamer_app.preview.p182")
ACTIVITY = PKG + "/ru.zamer.zamer_app.MainActivity"
OUT = Path("android-proof")
OUT.mkdir(exist_ok=True)
EVIDENCE = FieldEvidence(OUT)


def adb(*args, timeout=30):
    return subprocess.check_output(
        ["adb", "-s", "emulator-5554", *args], timeout=timeout
    )


def capture(name):
    (OUT / (name + ".png")).write_bytes(adb("exec-out", "screencap", "-p", timeout=100))


def dump():
    adb("shell", "uiautomator", "dump", "/sdcard/field.xml", timeout=15)
    xml = adb("exec-out", "cat", "/sdcard/field.xml")
    nodes = []
    for node in ET.fromstring(xml).iter("node"):
        if node.get("package") != PKG:
            continue
        for key in ("text", "content-desc"):
            label = node.get(key, "").strip()
            if label:
                nodes.append((label, node.get("bounds")))
    return nodes, xml


def screen(name, *markers):
    return EVIDENCE.screen(name, markers, dump=dump, capture=capture)

def tap(nodes, caption):
    candidates = [(text, box) for text, box in nodes if caption in text.splitlines()]
    if not candidates:
        candidates = [(text, box) for text, box in nodes if caption in text]
    for _, box in sorted(candidates, key=lambda n: len(n[0])):
        x1, y1, x2, y2 = map(int, re.findall(r"-?\d+", box))
        if x1 < x2 and y1 < y2:
            x, y = (x1+x2)//2, (y1+y2)//2
            EVIDENCE.event("tap", caption, "started", x=x, y=y)
            try:
                adb("shell", "input", "tap", str(x), str(y))
            except subprocess.SubprocessError as err:
                EVIDENCE.event("tap", caption, "failed", error=str(err))
                raise
            EVIDENCE.event("tap", caption, "sent")
            return
    EVIDENCE.event("tap", caption, "control-not-found")
    raise AssertionError("No control: " + caption)


def home():
    print(adb("shell", "am", "start", "-W", "-n", ACTIVITY, timeout=60).decode())
    return screen("home", "Продолжить", "Новый проект", "Недавние проекты", "Рабочие инструменты")


adb("shell", "input", "keyevent", "82")
adb("shell", "wm", "size", "720x1560" if os.environ.get("ZAMER_CHECK_PLAN") == "true" else "1080x2340")
adb("shell", "wm", "density", "300" if os.environ.get("ZAMER_CHECK_PLAN") == "true" else "440")
print(adb("install", "--no-streaming", "--abi", "x86_64", "apk/app-release.apk",
          timeout=170).decode())
adb("logcat", "-c")
first_home = home()
if os.environ.get("ZAMER_CHECK_PLAN") == "true":
    time.sleep(1)
    tap(first_home, "Финансы")
    finance = screen("finance", "Структура расходов")
    tap(finance, "Смета")
    estimate = screen("estimate", "Автосмета по объёмам")
    tap(estimate, "Автосмета по объёмам")
    auto = screen("auto-estimate", "Применить смету")
    tap(auto, "Материалы")
    materials = screen("auto-materials", "Ориентир")
    tap(materials, "Расход на м²")
    screen("norms", "Пересчитать закупки")
    adb("shell", "input", "keyevent", "4")
    screen("auto-return", "Ориентир")
    adb("shell", "input", "keyevent", "4")
    finance = screen("estimate-return", "Автосмета по объёмам")
    tap(finance, "Платежи")
    screen("payments", "Добавить платёж")
    adb("shell", "input", "keyevent", "4")
    first_home = screen("home-after-finance", "Рабочие инструменты")
    tap(first_home, "Продолжить работу")
    drawing = screen("plan-cad", "CAD · мм")
    def fan_bounds(nodes):
        return next(bounds for label, bounds in nodes if "Инструменты" in label)
    anchor = fan_bounds(drawing)
    # Highlight first, explicitly enter properties and check the fixed anchor.
    for name, x, y in (("cad-picked-bed", 144, 720), ("cad-picked-room", 187, 745),
                       ("cad-picked-wall", 332, 651), ("cad-cleared", 288, 475)):
        adb("shell", "input", "tap", str(x), str(y))
        time.sleep(.65)
        capture(name)
        if name in ("cad-picked-room", "cad-picked-wall"):
            focused = screen(name, "Инструменты")
            assert fan_bounds(focused) == anchor, "Fan moved on selection"
        if name == "cad-picked-room":
            adb("shell", "input", "tap", str(x), str(y))
            screen("cad-room-properties", "Название комнаты", "Объёмы комнаты")
            adb("shell", "input", "keyevent", "4")
            time.sleep(.65)
        if name == "cad-picked-wall":
            tap(focused, "Инструменты")
            tap(screen("cad-wall-fan", "Свойства"), "Свойства")
            props = screen("cad-wall-properties", "Толщина и высота")
            tap(props, "Приложения")
            files = screen("cad-wall-attachments", "Сохранить приложения")
            assert any("Галерея" in label for label, _ in files)
            assert any("Голосовая заметка" in label for label, _ in files)
            adb("shell", "input", "keyevent", "4")
            time.sleep(.65)
            adb("shell", "input", "keyevent", "4")
            time.sleep(.65)
    drawing = screen("cad-focus-return", "CAD · мм")
    tap(drawing, "Инструменты")
    expanded = screen("cad-light-fan", "Узлы")
    tap(expanded, "Свернуть")
    drawing = screen("cad-light-closed","CAD · мм")
    tap(drawing, "План во весь экран")
    focus = screen("plan-fullscreen", "Вернуть панели")
    tap(focus, "Вернуть панели")
    drawing = screen("focus-closed", "CAD · мм")
    tap(drawing, "CAD · мм")
    layers = screen("cad-layers", "Прямоугольная комната")
    tap(layers, "Объёмы")
    summary = screen("putty-apartment", "Вся квартира", "По комнатам")
    tap(summary, "Стены")
    trial = screen("putty-uniform-preview", "Пробный расчёт")
    tap(trial, "По комнатам")
    screen("putty-apartment-return", "Вся квартира", "По комнатам")
    adb("shell", "input", "keyevent", "4")
    tap(screen("after-putty","CAD · мм"), "CAD · мм")
    layers = screen("cad-layers-return", "Конструкции")
    tap(layers, "Конструкции")
    tap(screen("structural-menu","Круглая колонна"),"Круглая колонна")
    screen("column-preview","Применить к плану")
    adb("shell","input","keyevent","4")
    tap(screen("after-column","CAD · мм"), "CAD · мм")
    layers=screen("cad-tools-p2","Прямоугольная комната")
    tap(layers, "Прямоугольная комната")
    screen("precision-room", "Применить построение")
    adb("shell", "input", "keyevent", "4")
    drawing = screen("cad-return", "CAD · мм")
    tap(drawing, "CAD · мм")
    tap(screen("survey-layers", "Контрольный обмер"), "Контрольный обмер")
    tap(screen("survey-room", "Стена 1–2"), "Стена 1–2")
    screen("survey-input", "Факт", "Записать")
    adb("shell", "input", "text", "2820")
    time.sleep(.5)
    if b"mInputShown=true" in adb("shell", "dumpsys", "input_method"):
        adb("shell", "input", "keyevent", "4")
    tap(screen("survey-entry", "Записать"), "Записать")
    screen("survey-measured", "2820")
    adb("shell", "input", "keyevent", "4")
    tap(screen("survey-return", "CAD · мм"), "CAD · мм")
    tap(screen("draft-layers", "Черчение"), "Черчение")
    tap(screen("draft-tools", "Полилиния"), "Линия")
    screen("draft-start", "Линия")
    adb("shell", "input", "tap", "185", "700")
    adb("shell", "input", "tap", "480", "840")
    drawing = screen("cad-annotated", "Показать вид сверху")
    tap(drawing, "Показать вид сверху")
    for _ in range(90):
        logs = (OUT / "stream.log").read_bytes()[-12000:]
        if b"P91 frame" in logs or b"P91 unavailable" in logs:
            break
        time.sleep(1)
    print(logs.decode(errors="replace"))
    time.sleep(1)
    capture("plan-rendered")
    assert b"P91 frame" in logs, "No native P91 frame in the plan editor"
    plan = screen("plan-return", "Перейти в CAD")
    # Move off centre before changing tools. Compare the same physical
    # pixels on return, outside the floating controls and headers.
    adb("shell", "input", "swipe", "370", "779", "424", "740", "620")
    plan = screen("plan-offset", "Перейти в CAD")
    def sample_viewport():
        import struct
        raw = adb("exec-out", "screencap", timeout=100)
        width, height, fmt = struct.unpack_from("<III", raw)
        assert fmt in (1, 2)
        start = len(raw)-width*height*4
        return [raw[start+4*(width*y+x)+1]
                for y in range(height*3//8, height*7//10, 4)
                for x in range(width//5, width*4//5, 4)]
    before = sample_viewport()
    tap(plan, "Пол")
    floor = screen("floor", "Направление", "Старт")
    assert not any("Плинтус" in label for label, _ in floor)
    tap(floor, "Инструменты")
    floor = screen("floor-fan","Плинтус")
    tap(floor, "Свернуть")
    floor = screen("floor-return","Инструменты")
    tap(floor, "Объекты")
    objects = screen("objects", "Добавить", "Удалить")
    tap(objects,"Добавить")
    catalog = screen("objects-full-catalog", "Каталог")
    assert any("Мягкая мебель" in label for label, _ in catalog), catalog
    tap(catalog, "Мягкая мебель")
    screen("catalog-sofas", "Мягкая мебель")
    adb("shell","input","swipe","3","565","620","567","360")
    objects = screen("objects-swipe-back", "Объекты")
    assert any("Добавить" in label for label, _ in objects), objects
    assert not any("Мягкая мебель" in label for label, _ in objects), objects
    tap(objects, "Электрика")
    electrical = screen("electrical-integrated", "Тест света")
    tap(electrical, "Инжен.")
    engineering = screen("engineering-shared", "Тёплый пол")
    tap(engineering, "Параметры")
    settings = screen("engineering-settings", "К плану")
    tap(settings, "К плану")
    engineering = screen("engineering-return", "Параметры")
    tap(engineering, "План")
    returned = screen("plan-after-layers", "Перейти в CAD")
    after = sample_viewport()
    difference = sum(abs(a-b) for a,b in zip(before,after))/len(before)
    print("Plan round-trip average pixel difference", difference, flush=True)
    assert difference < 5, "Plan shifted across workspaces"
    tap(returned, "Действия проекта")
    tap(screen("project-media", "Журнал объекта"), "Журнал объекта")
    screen("media-search", "Вся квартира")
    adb("shell","input","keyevent","4")
    tap(screen("back-from-media","Действия проекта"), "Действия проекта")
    tap(screen("project-documents", "Комплект чертежей"), "Комплект чертежей")
    screen("print-options","Поделиться PDF")
    adb("shell","input","keyevent","4")
    tap(screen("after-print", "Действия проекта"), "Действия проекта")
    tap(screen("project-versions", "Версии этажа"), "Версии этажа")
    tap(screen("versions", "Сохранить версию"), "Сохранить версию")
    tap(screen("save-version", "Новая версия"), "Сохранить")
    screen("version-saved", "Действия проекта")
    adb("shell", "am", "force-stop", PKG)
    tap(home(), "Продолжить работу")
    tap(screen("project-reopened","Действия проекта"), "Действия проекта")
    tap(screen("reopened-actions", "Версии этажа"), "Версии этажа")
    screen("checkpoint-reopened", "CAD 1")
    adb("shell", "input", "keyevent", "4")
    returned=screen("versions-return","Работы")
    tap(returned, "Работы")
    works = screen("work-overview", "Сформировать работы")
    tap(works, "Сформировать работы")
    preview = screen("work-preview", "Добавить задачи в график")
    tap(preview, "Порядок и паузы")
    screen("work-settings", "Промежуточная приёмка", "Один вид отделки")
    adb("shell", "input", "keyevent", "4")
    works = screen("work-return", "Сформировать работы")
    tap(works, "Развёртки")
    elevation = screen("elevation-a", "Проекция стены A готова")
    tap(elevation, "Чертёж")
    drawing = screen("elevation-window-cad", "На стене A")
    tap(drawing, "Отделка")
    elevation = screen("elevation-window-restored", "Проекция стены A готова")
    tap(elevation, "Выбрать стену B")
    wall = screen("elevation-b", "Проекция стены B готова")
    assert (OUT / "stream.log").read_bytes().count(b"P91 elevation ") >= 2
    tap(wall, "Чертёж")
    cad = screen("elevation-cad", "На стене B")
    tap(cad, "Отделка")
    wall = screen("elevation-restored", "Проекция стены B готова")
    adb("shell", "input", "swipe", "180", "605", "575", "605", "380")
    wall = screen("elevation-swipe", "Проекция стены A готова")
    tap(wall, "Во весь экран")
    full = screen("wall-full", "Свернуть")
    assert not any("На плане" in label for label, _ in full)
    tap(full, "Свернуть")
    wall = screen("wall-return", "На стене A")
    tap(wall, "без проёмов")
    screen("elevation-material", "Площадь стены")
    adb("shell", "input", "keyevent", "4")
    wall = screen("elevation-gallery", "На стене A")
    tap(wall, "Размеры")
    clean = screen("elevation-clean", "На стене A")
    tap(clean, "Размеры")
    tap(wall, "Слои и правка")
    tools = screen("elevation-tools", "Привязки")
    tap(tools, "Высота помещения")
    height = screen("height-edit", "Сохранить")
    adb("shell", "input", "keyevent", "123", "67", "67", "67", "67")
    adb("shell", "input", "text", "2760")
    time.sleep(1)
    tap(height, "Сохранить")
    changed = screen("elevation-changed", "На стене A")
    time.sleep(2)
    adb("shell", "am", "force-stop", PKG)
    tap(home(), "Меню и настройки")
    tap(screen("home-menu", "Запоминать последний проект"), "Развёртки")
    restored = screen("elevation-reopened", "Проекция стены A готова")
    tap(restored, "Слои и правка")
    screen("height-restored", "2760 мм")
    adb("shell", "am", "force-stop", PKG)
    tap(list(reversed(home())), "3D")
    native = screen("elevation-3d", "Вид и слои")
    # Android 34 screencap returns a 16-byte header followed by RGBA pixels.
    # Sample the centre, excluding the native menu, header and tool rail.
    import struct
    for attempt in range(10):
        assert not any("Ошибка GPU" in label for label, _ in native), native
        raw = adb("exec-out", "screencap", timeout=100)
        width, height, fmt = struct.unpack_from("<III", raw)
        assert fmt in (1, 2) and len(raw) >= width*height*4, (width, height, fmt)
        offset = len(raw) - width*height*4
        samples = [sum(raw[i:i+3])//3
                   for y in range(height//3, 2*height//3, 5)
                   for x in range(width//4, 3*width//4, 5)
                   for i in [offset + 4*(y*width+x)]]
        if sum(v > 80 for v in samples) > len(samples)//10 and max(samples)-min(samples)>35:
            capture("elevation-3d")
            break
        time.sleep(2)
        native, _ = dump()
    else:
        capture("missing-scene")
        raise AssertionError("Native scene did not render inside viewport")
    tap(native, "Вид и слои")
    screen("view-options", "Вписать квартиру","Старт прогулки")
    print("P91 editor projection and shared tabs exercised")
    adb("shell","input","keyevent","4")
    tap(screen("walk-entry","Прогулка"), "Прогулка")
    tap(screen("walk-start","Движение и свет"),"Движение и свет")
    tap(screen("walk-tools","Время суток"),"Время суток")
    tap(screen("walk-time","Ночь"),"Ночь")
    tap(screen("walk-night","Движение и свет"),"Движение и свет")
    tap(screen("walk-at-night","К выключателю"),"К выключателю")
    view = screen("walk-focused","Движение и свет")
    pad = next(box for label,box in view if "левый джойстик" in label)
    l,t,r,b = map(int,re.findall(r"-?\d+",pad))
    time.sleep(5)
    capture("switch-off")
    for number in [1,0]:
        adb("shell","input","tap",str((l+r)//2),str((t+b)//2))
        marker = ("Walk key active="+str(number)).encode()
        for attempt in range(35):
            if marker in (OUT / "stream.log").read_bytes():break
            time.sleep(1)
        else: raise AssertionError("Walk did not toggle demo group "+str(number))
        time.sleep(5)
        capture("switch-on" if number else "switch-restored")
    print("Walk switch off-on-off verified")
    tap(screen("walk-lamp-controls","Движение и свет"),"Движение и свет")
    tap(screen("walk-light-sheet","Настроить свет"),"Настроить свет")
    tap(screen("light-settings","Лента под шкафами","Яркость","Температура"),"Лента под шкафами")
    time.sleep(2)
    tap(screen("led-enabled","Готово"),"Готово")
    screen("walk-after-led","Движение и свет")
    print("Night mode and lighting controls exercised")
    raise SystemExit(0)
if PKG.endswith(".cashmere"):
    tap(first_home, "Щит")
    board = screen("cashmere-board-direct", "предварительная компоновка", "нельзя собирать щит")
    labels = [label for label, _ in board]
    assert any("Компоновка" in label for label in labels)
    assert any("Главная" in label for label in labels)
    tap(board, "Главная")
    first_home = screen("cashmere-home-return", "Продолжить", "Рабочие инструменты")
    tap(first_home, "Электрика")
    electrical = screen("cashmere-electrical-direct", "Точки и трассы", "Нагрузки")
    assert any("Главная" in label for label, _ in electrical)
    tap(electrical, "План")
    plan = screen("plan", "Узлы", "Перейти в CAD")
else:
    tap(first_home, "Продолжить")
    plan = screen("plan", "Узлы", "Перейти в CAD")
tap(plan, "Пол")
floor = screen("floor", "Направление", "Старт")
tap(floor, "Инструменты")
floor = screen("floor-fan","Плинтус")
tap(floor, "Плинтус")
screen("plinth", "Периметр", "Дверные проёмы")
adb("shell", "input", "keyevent", "4")
time.sleep(1)
adb("shell", "am", "force-stop", PKG)
tap(home(), "Продолжить")
restored = screen("resumed", "Направление", "Старт")
tap(restored, "Объекты")
objects = screen("objects", "Добавить", "Удалить")
tap(objects, "Электрика")
screen("electric", "Щит", "Нагрузки", "Точки и трассы")
print("Field APK start, room quantity, restart, objects and electrical verified.")
