// Self-check for SpokenCommand: the command without the name, the TV and Sara's echo. Run from the repo root:
// swiftc -parse-as-library -o /tmp/spokencommandcheck Sara/Speech/SpokenCommand.swift Checks/SpokenCommandCheck.swift && /tmp/spokencommandcheck
@main
enum SpokenCommandCheck {
    static func main() {
        func check(_ heard: String, _ hint: String, _ expected: String, name: String? = "сара", echo: Set<String> = []) {
            let got = SpokenCommand.text(in: heard, hint: hint, name: name, echo: echo)
            precondition(got == expected, "\(heard) -> \(got), not \(expected)")
        }
        check("Сара, включи свет на кухне.", "включи свет на кухне", "включи свет на кухне")
        check("Кофейку заварю. Сара, включи свет.", "включи свет", "включи свет")
        check("Салют, включи свет в офисе.", "включи свет в офисе", "включи свет в офисе")
        check("Саран. Какая погода?", "какая погода", "Какая погода")
        check("Сар, включи свет.", "включи свет", "включи свет")
        check("Включи синхронизацию телевизора.", "синхронизацию", "Включи синхронизацию телевизора")
        check("Так что. Включи свет на кухне. Он ушёл.", "включи свет", "Включи свет на кухне", name: nil)
        check("Выключи свет.", "привет", "Выключи свет", name: nil)
        check("Сара.", "", "")
        check("", "включи свет", "")
        check("Поставь 22°.", "поставь 22", "Поставь 22°", name: nil)
        check("Сейчас двадцать градусов выключи", "выключи", "выключи", name: nil, echo: ["сейчас", "двадцать", "градусов"])
        print("ok")
    }
}
