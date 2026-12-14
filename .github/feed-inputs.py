"""Only the disposable simulator build gets an input driver. Production method bodies are unchanged."""
from pathlib import Path
p=Path('DogWalk/DogWalkApp.swift')
s=p.read_text()
entry='                .onOpenURL { url in'
assert s.count(entry)==1
s=s.replace(entry,'''                .task { @MainActor in
                    if ProcessInfo.processInfo.arguments.contains("--exercise-recorder") {
                        try? await Task.sleep(for: .seconds(1))
                        for action in ["start", "pee", "poop"] {
                            handleIncomingURL(URL(string: "dogwalk://" + action)!)
                            try? await Task.sleep(for: .seconds(1))
                        }
                    }
                }
'''+entry)
p.write_text(s)
