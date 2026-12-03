import Foundation

/// Swift version of src/particles.c. Must stay in step with it.
final class ParticlesApiImpl: ParticlesHostApi {
  func step(
    transforms: [UInt8], velocities: [UInt8], count: Int64, dt: Double, width: Double,
    height: Double, ax: Double, ay: Double, attraction: Double
  ) throws -> [UInt8] {
    let n = min(Int(count), transforms.count / 16, velocities.count / 8)
    let dt = Float(dt)
    let width = Float(width)
    let height = Float(height)
    let ax = Float(ax)
    let ay = Float(ay)
    let impulse = Float(attraction) * dt
    let velocityOffset = transforms.count / 4

    var result = transforms
    result.append(contentsOf: velocities)
    result.withUnsafeMutableBytes { raw in
      let t = raw.bindMemory(to: Float.self)
      let v = UnsafeMutableBufferPointer(rebasing: t[velocityOffset...])
      for i in 0..<n {
        var x = t[i * 4 + 2]
        var y = t[i * 4 + 3]
        var vx = v[i * 2]
        var vy = v[i * 2 + 1]

        let dx = ax - x
        let dy = ay - y
        let pull = impulse / ((dx * dx + dy * dy).squareRoot() + 1)
        vx += dx * pull
        vy += dy * pull

        x += vx * dt
        y += vy * dt
        if x < 0 { vx = abs(vx); x = 0 } else if x > width { vx = -abs(vx); x = width }
        if y < 0 { vy = abs(vy); y = 0 } else if y > height { vy = -abs(vy); y = height }

        t[i * 4 + 2] = x
        t[i * 4 + 3] = y
        v[i * 2] = vx
        v[i * 2 + 1] = vy
      }
    }
    return result
  }
}
