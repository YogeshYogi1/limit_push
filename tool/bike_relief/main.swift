import AppKit
// Fine relief from the photos: each pixel's brightness over that of its surroundings.
func load(_ p: String) -> ([Float], Int, Int) {
  let r = NSBitmapImageRep(data: try! Data(contentsOf: URL(fileURLWithPath: p)))!
  let w = r.pixelsWide, h = r.pixelsHigh
  var px = [UInt8](repeating: 0, count: w*h*4)
  let c = CGContext(data: &px, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w*4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
  c.draw(r.cgImage!, in: CGRect(x: 0, y: 0, width: w, height: h))
  var o = [Float](repeating: 0, count: w*h)
  for i in 0..<w*h { let r = Float(px[i*4]), g = Float(px[i*4+1]), b = Float(px[i*4+2])
    // Strongly coloured or white pixels are paint or background: leave them out.
    let l = (0.3*r+0.59*g+0.11*b)/255
    o[i] = (l > 0.66 || max(r,g,b)-min(r,g,b) > 60) ? -1 : l }
  return (o, w, h)
}
func relief(_ a: [Float], _ w: Int, _ h: Int, _ s: Float) -> [Float] {
  let R = Int(s*2.5); let k = (-R...R).map { expf(-Float($0*$0)/(2*s*s)) }
  var v = a.map { $0 < 0 ? Float(0) : $0 }, m = a.map { $0 < 0 ? Float(0) : Float(1) }
  for dir in 0..<2 { var nv = v, nm = m
    for y in 0..<h { for x in 0..<w { var sv: Float = 0, sm: Float = 0
      for i in -R...R { let xx = dir == 0 ? x+i : x, yy = dir == 0 ? y : y+i
        if xx < 0 || yy < 0 || xx >= w || yy >= h { continue }
        sv += v[yy*w+xx]*k[i+R]; sm += m[yy*w+xx]*k[i+R] }
      nv[y*w+x] = sv; nm[y*w+x] = sm } }
    v = nv; m = nm }
  // Edges of what was left out are half background, so leave them out too.
  var near = [Bool](repeating: false, count: w*h)
  for y in 0..<h { for x in 0..<w where a[y*w+x] < 0 { for j in max(0,y-2)...min(h-1,y+2) { for i in max(0,x-2)...min(w-1,x+2) { near[j*w+i] = true } } } }
  return (0..<w*h).map { near[$0] || m[$0] < 1 ? 1 : min(1.8, max(0.45, (a[$0]+0.04)/(v[$0]/m[$0]+0.04))) }
}
func inside(_ x: Float, _ y: Float, _ p: [(Float, Float)]) -> Bool {
  var c = false; var j = p.count-1
  for i in 0..<p.count { if (p[i].1 > y) != (p[j].1 > y) && x < (p[j].0-p[i].0)*(y-p[i].1)/(p[j].1-p[i].1)+p[i].0 { c.toggle() }; j = i }
  return c
}
func cubic(_ a: [Float], _ w: Int, _ h: Int, _ x: Float, _ y: Float) -> Float {
  func at(_ i: Int, _ j: Int) -> Float { a[min(h-1,max(0,j))*w+min(w-1,max(0,i))] }
  func f(_ t: Float) -> [Float] { [(-t+2*t*t-t*t*t)/2, (2-5*t*t+3*t*t*t)/2, (t+4*t*t-3*t*t*t)/2, (t*t*t-t*t)/2] }
  let i = Int(floorf(x)), j = Int(floorf(y)); let u = f(x-Float(i)), v = f(y-Float(j)); var s: Float = 0
  for b in 0..<4 { for c in 0..<4 { s += u[c]*v[b]*at(i+c-1, j+b-1) } }
  return s
}
let A = CommandLine.arguments
let (ra, rw, rh) = load(A[1]); let rr = relief(ra, rw, rh, 9)
let (la, lw, lh) = load(A[2]); let lr = relief(la, lw, lh, 9)
let area: [(Float, Float)] = [(425,366),(590,362),(645,318),(705,298),(782,312),(745,352),(800,388),(806,412),(895,414),(880,450),(830,512),(800,640),(735,655),(600,660),(480,655),(462,600),(300,612),(235,620),(235,578),(440,505),(470,420)]
let N = 2048; var out = [UInt8](repeating: 128, count: N*N)
for j in 0..<N { for i in 0..<N {
  let x = 130+Float(i)/2, right = j < N/2; let y = 150+Float(right ? j : j-N/2)/2
  if !inside(x, y, area) { continue }
  var v: Float = 1
  if right {
    // No badges or lettering.
    if hypotf(x-658, y-553) < 17 || (x > 640 && x < 700 && y > 328 && y < 350) { continue }
    v = cubic(rr, rw, rh, x, y)
  } else {
    let q = (680-x)/1.03, r = (y-336.5)/1.045
    if q < 1 || r < 1 || q > 358 || r > 332 { continue }
    if q > 290 && q < 340 && r > 224 && r < 252 { continue }
    let edge = min(1, min(q, r, 359-q, 333-r)/12)
    v = 1+(cubic(lr, lw, lh, q, r)-1)*edge
  }
  out[j*N+i] = UInt8(min(255, max(0, v*128))) } }
let p = CGDataProvider(data: Data(out) as CFData)!
let g = CGImage(width: N, height: N, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: N, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: [], provider: p, decode: nil, shouldInterpolate: false, intent: .defaultIntent)!
try! NSBitmapImageRep(cgImage: g).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: A[3]))
