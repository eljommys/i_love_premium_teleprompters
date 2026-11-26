import Foundation
import Testing

@testable import PrompterCore

@Suite("Posición anclada al texto")
struct TextAnchorsTests {

    /// Un guion con un párrafo largo, una línea en blanco y un título corto,
    /// maquetado en dos pantallas que parten las líneas distinto.
    ///
    /// Texto: 120 caracteres de párrafo + "\n" + "\n" + 9 de título = 131.
    static let length = 131

    /// iPad: el párrafo cabe en 2 renglones de 60. Renglones de 100 puntos.
    static let wide: [LaidOutLine] = [
        LaidOutLine(top: 0, bottom: 100, start: 0, end: 60),
        LaidOutLine(top: 100, bottom: 200, start: 60, end: 121),
        LaidOutLine(top: 200, bottom: 300, start: 121, end: 122),
        LaidOutLine(top: 300, bottom: 400, start: 122, end: 131),
    ]

    /// Móvil: el mismo párrafo necesita 6 renglones de 20. Renglones de 30.
    static let narrow: [LaidOutLine] =
        (0..<6).map { i in
            LaidOutLine(
                top: Double(i) * 30, bottom: Double(i + 1) * 30,
                start: i * 20, end: i == 5 ? 121 : (i + 1) * 20)
        } + [
            LaidOutLine(top: 180, bottom: 210, start: 121, end: 122),
            LaidOutLine(top: 210, bottom: 240, start: 122, end: 131),
        ]

    @Test("la misma fracción de altura no es la misma palabra en dos pantallas")
    func heightFractionDisagrees() {
        // Esto es el fallo de antes: el 50 % de la altura del iPad está al
        // principio de la línea en blanco, el del móvil todavía en el párrafo.
        let ipad = TextAnchors(lines: Self.wide, travel: 400, length: Self.length)
        let phone = TextAnchors(lines: Self.narrow, travel: 240, length: Self.length)
        let ipadChar = ipad.shared(fromLocal: 0.5)
        let phoneChar = phone.shared(fromLocal: 0.5)
        #expect(abs(ipadChar - phoneChar) > 0.05)
    }

    @Test("la posición compartida cae en el mismo carácter en las dos pantallas")
    func sharedPositionAgrees() {
        let ipad = TextAnchors(lines: Self.wide, travel: 400, length: Self.length)
        let phone = TextAnchors(lines: Self.narrow, travel: 240, length: Self.length)

        // El título, en el iPad, a la altura de la línea de lectura.
        let shared = ipad.shared(fromLocal: 350.0 / 400)
        let onPhone = phone.local(fromShared: shared) * 240
        // En el móvil tiene que caer dentro del renglón del título.
        #expect(onPhone > 210 && onPhone < 240)

        // Y vuelve al mismo sitio del iPad.
        let back = ipad.local(fromShared: phone.shared(fromLocal: onPhone / 240)) * 400
        #expect(abs(back - 350) < 0.001)
    }

    @Test("principio y final coinciden en todas las pantallas")
    func endpointsMatch() {
        let phone = TextAnchors(lines: Self.narrow, travel: 240, length: Self.length)
        #expect(phone.shared(fromLocal: 0) == 0)
        #expect(phone.shared(fromLocal: 1) == 1)
        #expect(phone.local(fromShared: 0) == 0)
        #expect(phone.local(fromShared: 1) == 1)
    }

    @Test("el renglón vacío de un salto final no impide llegar al final")
    func trailingEmptyLineIsAbsorbed() {
        // Un guion que acaba en salto de línea deja debajo un renglón sin
        // caracteres. Sin absorberlo, la posición 1 se traducía a su principio
        // y el aparato no terminaba nunca.
        let lines = [
            LaidOutLine(top: 0, bottom: 50, start: 0, end: 10),
            LaidOutLine(top: 50, bottom: 100, start: 10, end: 10),
        ]
        let anchors = TextAnchors(lines: lines, travel: 100, length: 10)
        #expect(anchors.local(fromShared: 1) == 1)
        #expect(abs(anchors.local(fromShared: 0.5) - 0.5) < 0.0001)
    }

    @Test("sin maquetación es la traducción neutra")
    func identityWithoutLayout() {
        let anchors = TextAnchors(lines: [], travel: 0, length: 0)
        #expect(anchors.isIdentity)
        #expect(anchors.shared(fromLocal: 0.37) == 0.37)
        #expect(anchors.local(fromShared: 0.37) == 0.37)
    }

    @Test("nunca devuelve algo fuera de 0...1 ni un NaN")
    func staysInRange() {
        let phone = TextAnchors(lines: Self.narrow, travel: 240, length: Self.length)
        for value in [-1, 2, Double.nan, Double.infinity] {
            let a = phone.shared(fromLocal: value)
            let b = phone.local(fromShared: value)
            #expect(a.isFinite && a >= 0 && a <= 1)
            #expect(b.isFinite && b >= 0 && b <= 1)
        }
    }

    @Test("ir y volver deja la posición donde estaba")
    func roundTrip() {
        let phone = TextAnchors(lines: Self.narrow, travel: 240, length: Self.length)
        for step in 0...100 {
            let local = Double(step) / 100
            let back = phone.local(fromShared: phone.shared(fromLocal: local))
            #expect(abs(back - local) < 1e-9)
        }
    }
}
