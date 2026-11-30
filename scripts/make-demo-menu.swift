// Renders the bundled demo menu (App/Resources/sample-menu.png): Japanese + Spanish.
// Usage: swift scripts/make-demo-menu.swift App/Resources/sample-menu.png
//
// Most Japanese lines are exact pack spellings, so the rules pass settles them. Four are real
// dishes written the way menus really vary, so only the on-device model can name them:
//   茶わんむし (kana for 碗蒸), 濃厚とんこつらぁめん (modifier + stylized らぁめん),
//   季節の天ぷら盛り (described, not 盛り合わせ), だし巻き玉子 (玉子 for 卵).
// かき玉汁 (egg-drop soup) is not in the pack, but the allergen table knows かき玉 = egg.
// 季節の炊き合わせ (seasonal simmered vegetables) is not in the pack and has no table term, so
// the rules can only say ASK and any model pick stays an unconfirmed guess.
// 抹茶アイス (matcha ice cream) is in no list and names no allergen, so it is the dish the
// demo explains: the cloud Explain reads Wikipedia and finds the egg in it.
import AppKit

let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "sample-menu.png"
let lines: [(String, CGFloat)] = [
    ("お品書き", 44),
    ("揚げ出し豆腐　580円", 30),
    ("鶏の唐揚げ　680円", 30),
    ("海老天ぷら　880円", 30),
    ("茶わんむし　450円", 30),
    ("胡麻和え　380円", 30),
    ("味噌ラーメン　950円", 30),
    ("濃厚とんこつらぁめん　980円", 30),
    ("季節の天ぷら盛り　1200円", 30),
    ("だし巻き玉子　520円", 30),
    ("かき玉汁　300円", 30),
    ("季節の炊き合わせ　650円", 30),
    ("抹茶アイス　400円", 30),
    ("", 20),
    ("MENÚ DEL DÍA", 40),
    ("Gambas al ajillo  9,50 €", 28),
    ("Tortilla española  6,00 €", 28),
    ("Croquetas de jamón  7,50 €", 28),
    ("Pulpo a la gallega  14,00 €", 28),
    ("Ensalada con nueces  8,00 €", 28),
    ("Flan de huevo  4,50 €", 28),
]
let W: CGFloat = 900, H: CGFloat = 1360
let img = NSImage(size: NSSize(width: W, height: H))
img.lockFocus()
NSColor(calibratedRed: 0.98, green: 0.96, blue: 0.90, alpha: 1).setFill()
NSRect(x: 0, y: 0, width: W, height: H).fill()
var y = H - 80
for (text, size) in lines {
    let font = NSFont(name: "Hiragino Mincho ProN", size: size) ?? NSFont.systemFont(ofSize: size)
    let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor(white: 0.1, alpha: 1)]
    NSAttributedString(string: text, attributes: attrs).draw(at: NSPoint(x: 60, y: y))
    y -= size * 1.9
}
img.unlockFocus()
let rep = NSBitmapImageRep(data: img.tiffRepresentation!)!
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
print("wrote", out)
