import Testing
@testable import WebhookMux

@Suite struct SecretProviderTests {
    @Test func mockProviderSetReplaceDelete() throws {
        let secrets = MockSecrets()
        #expect(secrets.value(for: "alias") == nil)

        try secrets.setValue("first", for: "alias")
        #expect(secrets.value(for: "alias") == "first")
        #expect(secrets.aliases == ["alias"])

        try secrets.setValue("second", for: "alias")
        #expect(secrets.value(for: "alias") == "second")
        #expect(secrets.aliases == ["alias"])

        try secrets.deleteValue(for: "alias")
        #expect(secrets.value(for: "alias") == nil)
        #expect(secrets.aliases.isEmpty)
    }

    @Test func keychainServiceMatchesBundleIdentifier() {
        #expect(KeychainSecrets().service == "local.vds.WebhookMux")
    }

    @Test func definedAliasesAreStable() {
        #expect(SecretAlias.all == ["pushover-token", "pushover-user", "grok-bearer"])
        #expect(Set(SecretAlias.all).count == 3)
    }
}
