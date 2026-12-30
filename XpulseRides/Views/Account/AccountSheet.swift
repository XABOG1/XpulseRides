import AuthenticationServices
import SwiftUI

struct AccountSheet: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var appState: AppState

    @State private var isCreatingAccount = false
    @State private var displayName = ""
    @State private var email = ""
    @State private var password = ""
    @State private var isBusy = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            Form {
                if let session = appState.session {
                    Section("Cuenta activa") {
                        HStack(spacing: 12) {
                            Image(systemName: "person.crop.circle.fill")
                                .font(.largeTitle)
                                .foregroundStyle(AppTheme.accent)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(session.user.displayName)
                                    .font(.headline)
                                Text(session.user.email)
                                    .font(.caption)
                                    .foregroundStyle(AppTheme.textSecondary)
                                Text("Proveedor: \(session.user.provider.label)")
                                    .font(.caption2)
                                    .foregroundStyle(AppTheme.textTertiary)
                            }
                        }
                    }

                    Section("Sincronización") {
                        Text(appState.syncStatus.description)
                            .font(.subheadline)
                        Button {
                            Task { await appState.syncNow() }
                        } label: {
                            Label("Sincronizar ahora", systemImage: "arrow.triangle.2.circlepath")
                        }
                        .disabled(!AppConfig.isCloudConfigured)
                    }

                    Section {
                        Button("Cerrar sesión", role: .destructive) {
                            Task {
                                await appState.signOut()
                            }
                        }
                    }
                } else {
                    if !AppConfig.isCloudConfigured {
                        Section {
                            Text("Modo local activo. Configura `supabaseURL` y `supabaseAnonKey` en `AppConfig.swift` para activar cuentas en la nube y sincronización entre dispositivos.")
                                .font(.caption)
                                .foregroundStyle(AppTheme.textSecondary)
                        }
                    }

                    Section("Inicio rápido") {
                        SignInWithAppleButton(.signIn) { request in
                            request.requestedScopes = [.fullName, .email]
                        } onCompletion: { result in
                            handleAppleResult(result)
                        }
                        .signInWithAppleButtonStyle(.white)
                        .frame(height: 46)
                    }

                    Section(isCreatingAccount ? "Crear cuenta" : "Iniciar sesión con correo") {
                        if isCreatingAccount {
                            TextField("Nombre", text: $displayName)
                        }
                        TextField("Correo electrónico", text: $email)
                            .textInputAutocapitalization(.never)
                            .keyboardType(.emailAddress)
                            .autocorrectionDisabled()
                        SecureField("Contraseña", text: $password)

                        if let errorMessage {
                            Text(errorMessage)
                                .font(.caption)
                                .foregroundStyle(AppTheme.danger)
                        }

                        Button {
                            submitEmailAuth()
                        } label: {
                            HStack {
                                Spacer()
                                if isBusy {
                                    ProgressView()
                                } else {
                                    Text(isCreatingAccount ? "Crear cuenta" : "Iniciar sesión")
                                        .fontWeight(.bold)
                                }
                                Spacer()
                            }
                        }
                        .disabled(isBusy || email.isEmpty || password.count < 6)

                        Button(isCreatingAccount ? "¿Ya tienes cuenta? Inicia sesión" : "¿No tienes cuenta? Regístrate") {
                            isCreatingAccount.toggle()
                            errorMessage = nil
                        }
                        .font(.caption)
                    }

                    Section {
                        Text("Si agregas inicio de sesión con Google en el futuro mediante el SDK oficial `GoogleSignIn-iOS`, conserva Sign in with Apple para cumplir las normas de revisión del App Store.")
                            .font(.caption2)
                            .foregroundStyle(AppTheme.textTertiary)
                    }
                }
            }
            .navigationTitle("Cuenta")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Listo") { dismiss() }
                }
            }
        }
    }

    private func handleAppleResult(_ result: Result<ASAuthorization, Error>) {
        switch result {
        case .success(let auth):
            guard let credential = auth.credential as? ASAuthorizationAppleIDCredential else { return }
            isBusy = true
            errorMessage = nil
            Task {
                defer { isBusy = false }
                do {
                    try await appState.handleAppleSignIn(credential: credential)
                } catch {
                    errorMessage = error.localizedDescription
                }
            }
        case .failure(let error):
            if let authError = error as? ASAuthorizationError, authError.code == .canceled {
                return
            }
            errorMessage = error.localizedDescription
        }
    }

    private func submitEmailAuth() {
        isBusy = true
        errorMessage = nil
        Task {
            defer { isBusy = false }
            do {
                if isCreatingAccount {
                    try await appState.signUp(email: email, password: password, displayName: displayName)
                } else {
                    try await appState.signIn(email: email, password: password)
                }
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}
