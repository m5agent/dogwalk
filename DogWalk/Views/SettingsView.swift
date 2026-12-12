import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var health: HealthKitService
    @EnvironmentObject private var store: WalkTagStore

    @State private var newDogName = ""
    @State private var showAddDog = false

    var body: some View {
        NavigationStack {
            Form {
                Section("狗") {
                    ForEach(store.dogs) { dog in
                        Text(dog.name)
                    }
                    .onDelete { offsets in
                        let deleting = offsets.map { store.dogs[$0] }
                        deleting.forEach(store.deleteDog)
                    }

                    Button {
                        showAddDog = true
                    } label: {
                        Label("添加狗", systemImage: "plus")
                    }
                }

                Section("健康数据") {
                    Button {
                        Task { await health.requestAuthorization() }
                    } label: {
                        Label("授权读取健康数据", systemImage: "heart.text.square")
                    }

                    Text("只读：训练、路线、距离、活动热量、心率。App 不会写入健康，也不会把数据传到任何服务器。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)

                    if let error = health.errorMessage {
                        Text(error)
                            .font(.footnote)
                            .foregroundStyle(.red)
                    }
                }

                Section("关于") {
                    LabeledContent("版本", value: appVersion)
                    Text("本地优先：狗、标签和备注都存在本机；训练数据在健康 App。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("设置")
            .alert("添加狗", isPresented: $showAddDog) {
                TextField("名字", text: $newDogName)
                Button("取消", role: .cancel) {
                    newDogName = ""
                }
                Button("添加") {
                    store.addDog(name: newDogName)
                    newDogName = ""
                }
            } message: {
                Text("只需要一个名字，之后可以再加品种和头像。")
            }
        }
    }

    private var appVersion: String {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.1"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
        return "\(version) (\(build))"
    }
}
