import Foundation
import Network
import Observation
import PrompterCore

/// Un anfitrión visto en la red local.
public struct DiscoveredHost: Identifiable, Equatable, Sendable {
    public let name: String
    public let endpoint: HostEndpoint

    public var id: String { endpoint.identityKey }

    public init(name: String, endpoint: HostEndpoint) {
        self.name = name
        self.endpoint = endpoint
    }
}

/// Estado del permiso de red local. Denegarlo no rompe la app: solo deja de
/// encontrar anfitriones, y este aparato sigue siendo utilizable en solitario.
public enum LocalNetworkAccess: Equatable, Sendable {
    case unknown
    case allowed
    case denied
}

/// Busca anfitriones por Bonjour para que unirse sea un toque y no teclear una
/// dirección.
@MainActor
@Observable
public final class BonjourBrowser {
    public private(set) var hosts: [DiscoveredHost] = []
    public private(set) var access: LocalNetworkAccess = .unknown

    @ObservationIgnored private var browser: NWBrowser?
    @ObservationIgnored private let serviceType: String
    @ObservationIgnored private var retryTask: Task<Void, Never>?

    public init(serviceType: String = PrompterService.type) {
        self.serviceType = serviceType
    }

    deinit {
        retryTask?.cancel()
        MainActor.assumeIsolated { browser?.cancel() }
    }

    public func start() {
        guard browser == nil else { return }

        let parameters = NWParameters()
        parameters.includePeerToPeer = true
        let browser = NWBrowser(
            for: .bonjour(type: serviceType, domain: nil), using: parameters)
        self.browser = browser

        browser.stateUpdateHandler = { [weak self] state in
            MainActor.assumeIsolated {
                guard let self else { return }
                switch state {
                case .ready:
                    self.access = .allowed
                    // Ya está buscando: el reintento que hubiera armado el
                    // estado de espera sobra.
                    self.retryTask?.cancel()
                    self.retryTask = nil
                case let .waiting(error):
                    // Sin permiso de red local el navegador se queda esperando
                    // para siempre en vez de fallar: hay que mirar el error
                    // para poder decírselo al usuario.
                    self.access = Self.isPolicyDenied(error) ? .denied : .unknown
                    // Y esperar tampoco es un estado del que se salga solo
                    // cuando lo que faltaba era la red: si no llega a estar
                    // listo, se empieza de nuevo.
                    guard self.access != .denied else { return }
                    self.restart(afterSeconds: 5)
                case let .failed(error):
                    self.access = Self.isPolicyDenied(error) ? .denied : .unknown
                    self.restart(afterSeconds: 2)
                case .cancelled:
                    // Lo ha cancelado el sistema, no nosotros: los nuestros no
                    // llegan aquí porque el manejador se suelta antes. Pasa en
                    // iOS al volver de segundo plano, y sin esto el aparato se
                    // queda sin ver a nadie el resto de la sesión.
                    self.browser = nil
                    self.restart(afterSeconds: 0.5)
                default:
                    break
                }
            }
        }

        browser.browseResultsChangedHandler = { [weak self] results, _ in
            MainActor.assumeIsolated {
                self?.hosts = Self.hosts(from: results)
            }
        }

        browser.start(queue: .main)
    }

    public func stop() {
        retryTask?.cancel()
        retryTask = nil
        tearDown()
        hosts = []
    }

    /// Vuelve a buscar desde cero.
    ///
    /// Hace falta al volver del segundo plano: el sistema puede haber cancelado
    /// el navegador mientras tanto, y `start()` no lo nota porque ve que ya hay
    /// uno puesto. La lista de antes se conserva hasta que lleguen resultados
    /// nuevos, para que no parpadee.
    public func refresh() {
        retryTask?.cancel()
        retryTask = nil
        tearDown()
        start()
    }

    /// Suelta el navegador SIN que su cancelación se nos vuelva a contar: el
    /// manejador de estado se quita antes, así el `.cancelled` que llega es
    /// siempre del sistema y no nuestro.
    private func tearDown() {
        browser?.stateUpdateHandler = nil
        browser?.browseResultsChangedHandler = nil
        browser?.cancel()
        browser = nil
    }

    private func restart(afterSeconds delay: Double) {
        tearDown()
        retryTask?.cancel()
        retryTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled else { return }
            self?.start()
        }
    }

    private static func hosts(from results: Set<NWBrowser.Result>) -> [DiscoveredHost] {
        results
            .compactMap { result -> DiscoveredHost? in
                guard case let .service(name, type, domain, _) = result.endpoint else { return nil }
                return DiscoveredHost(
                    name: name,
                    endpoint: .service(name: name, type: type, domain: domain))
            }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    private static func isPolicyDenied(_ error: NWError) -> Bool {
        if case let .posix(code) = error {
            return code == .EPERM || code == .EACCES
        }
        return false
    }
}

/// Identidad del servicio en la red. Un tipo propio y no un `_teleprompter._tcp`
/// genérico: así la lista de anfitriones no se llena de otras aplicaciones.
public enum PrompterService {
    public static let type = "_uprompter._tcp"
    public static let urlScheme = "uprompter"
}
