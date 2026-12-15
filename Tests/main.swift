import Foundation
final class Row {}
let b = LineBuffer("one\r\ntwo\n👩🏽‍💻😬\r\n")
let ref = NSMutableString(string:b.string)
for _ in 0..<12000 {
 let pos = Int.random(in:0...ref.length)
 let r = b.valid(NSRange(location:pos,length:Int.random(in:0...min(12,ref.length-pos))))
 let piece = ["🍎","👩🏽‍💻","\r\n","\n","abc\n","^^","есть","***","𝄞","行","𐍈",""].randomElement()!
 precondition((b.text(r) as NSString) == ref.substring(with:r) as NSString)
 b.replace(r,with:piece)
 ref.replaceCharacters(in:r,with:piece)
 precondition(b.string == ref as String && b.count == ref.length)
}
print("PASS 12000 replacements vs NSMutableString")
