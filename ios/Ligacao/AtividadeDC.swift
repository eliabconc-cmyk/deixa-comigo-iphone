import Foundation
#if canImport(ActivityKit)
import ActivityKit

/// Um trabalho da IA na Dynamic Island e na tela bloqueada (DC 4637).
@available(iOS 16.1, *)
struct TrabalhoAtributos: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var titulo: String
        var quem: String
        var feitos: Int
        var total: Int
        var agora: String?
        /// ia = trabalhando (roxo), precisa = precisa de você (vermelho), feita = pronto (verde), erro (laranja)
        var situacao: String
        var maisTrabalhos: Int
    }
    var url: String
}
#endif
