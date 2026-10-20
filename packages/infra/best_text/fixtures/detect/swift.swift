import Foundation

struct Point: Codable {
    var x: Double
    var y: Double
}

let points = [Point(x: 1, y: 2), Point(x: 3, y: 4)]
let total = points.reduce(0) { $0 + $1.x }
print("total \(total)")
