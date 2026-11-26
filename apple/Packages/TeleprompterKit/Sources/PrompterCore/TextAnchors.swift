import Foundation

/// Un renglón tal y como lo ha maquetado una pantalla: dónde cae en vertical,
/// en puntos desde el principio del texto, y qué caracteres lleva, en unidades
/// UTF-16 (las mismas que cuenta JavaScript, para que la página del navegador
/// hable el mismo idioma).
public struct LaidOutLine: Sendable, Equatable {
    public var top: Double
    public var bottom: Double
    public var start: Int
    public var end: Int

    public init(top: Double, bottom: Double, start: Int, end: Int) {
        self.top = top
        self.bottom = bottom
        self.start = start
        self.end = end
    }
}

/// Traduce entre la posición de ESTA pantalla y la posición en el guion.
///
/// **El porqué.** La posición se compartía como fracción de la altura del
/// texto, y cada aparato la aplicaba a su propia altura. Pero un móvil y un
/// iPad no parten las líneas igual: con otra letra y otro ancho, un párrafo
/// largo ocupa proporcionalmente muchos más renglones en el móvil que una
/// línea en blanco o un título corto. El 50 % de la altura del móvil no caía en
/// la misma palabra que el 50 % del iPad, y el desfase cambiaba a lo largo del
/// guion: en un trozo el mando iba por delante y en otro por detrás.
///
/// Lo que sí es igual en todas las pantallas es el texto. Así que lo que viaja
/// es **qué carácter está en la línea de lectura**, en fracción del guion
/// (0 = el primero, 1 = el final). Cada aparato lo convierte a su altura con
/// su propia maquetación, renglón a renglón: dentro de un renglón se reparte
/// lineal, que es como pasa por la línea de lectura mientras se lee.
///
/// La posición local sigue siendo la fracción del recorrido de esta pantalla,
/// que es en lo que avanza el guion y en lo que se mueve el dedo.
public struct TextAnchors: Sendable, Equatable {
    /// Puntos de quiebre, los dos en 0...1 y sin bajar nunca.
    private let local: [Double]
    private let shared: [Double]

    /// La traducción neutra: lo que vale mientras no hay maquetación medida.
    public static let identity = TextAnchors(local: [0, 1], shared: [0, 1])

    private init(local: [Double], shared: [Double]) {
        self.local = local
        self.shared = shared
    }

    public var isIdentity: Bool { self == .identity }

    /// Construye la tabla a partir de los renglones de esta pantalla.
    ///
    /// - Parameters:
    ///   - lines: los renglones, en cualquier orden.
    ///   - travel: el recorrido medido, en puntos: la altura del texto.
    ///   - length: la longitud del guion en unidades UTF-16.
    public init(lines: [LaidOutLine], travel: Double, length: Int) {
        guard travel.isFinite, travel > 0, length > 0, !lines.isEmpty else {
            self = .identity
            return
        }
        let total = Double(length)
        var xs: [Double] = [0]
        var ys: [Double] = [0]

        func append(_ x: Double, _ y: Double) {
            guard x.isFinite, y.isFinite else { return }
            // Nunca hacia atrás: una tabla que bajara tendría dos respuestas
            // para la misma pregunta.
            xs.append(Swift.min(1, Swift.max(xs[xs.count - 1], x / travel)))
            ys.append(Swift.min(1, Swift.max(ys[ys.count - 1], y / total)))
        }

        for line in lines.sorted(by: { $0.top < $1.top }) {
            append(line.top, Double(line.start))
            append(line.bottom, Double(line.end))
        }

        // El final del texto tiene que caer en el final del recorrido. Lo que
        // quede por debajo del último carácter —el renglón vacío que deja un
        // salto de línea final, por ejemplo— no lleva texto: se le da al
        // último renglón con texto. Si no, la posición 1 de otro aparato se
        // traduciría a un punto antes del final y este no llegaría a acabar.
        if let firstEnd = ys.firstIndex(where: { $0 >= 1 }) {
            xs.removeSubrange((firstEnd + 1)...)
            ys.removeSubrange((firstEnd + 1)...)
            xs[firstEnd] = 1
        } else {
            xs.append(1)
            ys.append(1)
        }

        self.init(local: xs, shared: ys)
    }

    /// De la fracción del recorrido de esta pantalla a la del guion.
    public func shared(fromLocal value: Double) -> Double {
        Self.interpolate(value, from: local, to: shared)
    }

    /// De la fracción del guion a la del recorrido de esta pantalla.
    public func local(fromShared value: Double) -> Double {
        Self.interpolate(value, from: shared, to: local)
    }

    /// Interpolación lineal por tramos sobre una tabla que nunca baja.
    ///
    /// Un tramo plano en el origen —un renglón sin caracteres visto desde el
    /// guion— no tiene una respuesta única: se toma su principio, que es donde
    /// empieza a verse ese trozo.
    private static func interpolate(_ value: Double, from xs: [Double], to ys: [Double])
        -> Double
    {
        guard value.isFinite else { return 0 }
        let x = Swift.min(1, Swift.max(0, value))
        // El primer punto que ya llega a x.
        var low = 0
        var high = xs.count - 1
        while low < high {
            let mid = (low + high) / 2
            if xs[mid] < x { low = mid + 1 } else { high = mid }
        }
        let upper = low
        guard upper > 0 else { return ys[0] }
        let lower = upper - 1
        let span = xs[upper] - xs[lower]
        guard span > 0 else { return ys[upper] }
        let t = (x - xs[lower]) / span
        return ys[lower] + (ys[upper] - ys[lower]) * t
    }
}
