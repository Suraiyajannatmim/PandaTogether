import AppIntents
import Foundation

/// The 20 expressions as an App Intents enum (Siri, Shortcuts, interactive widgets).
enum PandaExpression: String, AppEnum {
    case love = "LOVE", miss = "MISS", kiss = "KISS", hug = "HUG", sorry = "SORRY"
    case morning = "MORNING", night = "NIGHT", thinking = "THINKING", okay = "OKAY", call = "CALL"
    case hungry = "HUNGRY", sleepy = "SLEEPY", angry = "ANGRY", sad = "SAD", happy = "HAPPY"
    case jealous = "JEALOUS", excited = "EXCITED", proud = "PROUD", takecare = "TAKECARE", water = "WATER"

    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Expression"
    static var caseDisplayRepresentations: [PandaExpression: DisplayRepresentation] = [
        .love: "I love you", .miss: "I miss you", .kiss: "Kiss", .hug: "Hug", .sorry: "Sorry",
        .morning: "Good morning", .night: "Good night", .thinking: "Thinking of you", .okay: "Are you okay?",
        .call: "Call me", .hungry: "I am hungry", .sleepy: "I am sleepy", .angry: "I am angry", .sad: "I am sad",
        .happy: "I am happy", .jealous: "I am jealous", .excited: "I am excited", .proud: "Proud of you",
        .takecare: "Take care", .water: "Drink water",
    ]
}

/// Sends an expression to the partner's Panda through the existing /api/messages endpoint.
/// Works from Siri, the Shortcuts app and the interactive widget (shared Keychain session).
struct SendExpressionIntent: AppIntent {
    static var title: LocalizedStringResource = "Send to my partner’s Panda"
    static var description = IntentDescription("Sends one of the 20 expressions to your partner’s Panda.")
    static var openAppWhenRun: Bool = false

    @Parameter(title: "Expression", default: .love)
    var expression: PandaExpression

    init() {}
    init(expression: PandaExpression) { self.expression = expression }

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let label = Expressions.find(expression.rawValue)?.label ?? expression.rawValue
        do {
            try await PandaAPI.send(payload: expression.rawValue, id: UUID().uuidString.lowercased())
        } catch let error as PandaError {
            return .result(dialog: IntentDialog(stringLiteral: error.localizedDescription))
        }
        return .result(dialog: IntentDialog(stringLiteral: "Sent “\(label)” to your partner’s Panda."))
    }
}
