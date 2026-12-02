# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Overlay::SamlMetadataParser do
  # Sample Google Workspace IdP metadata XML
  let(:google_workspace_metadata) do
    <<~XML
      <?xml version="1.0" encoding="UTF-8"?>
      <md:EntityDescriptor xmlns:md="urn:oasis:names:tc:SAML:2.0:metadata"
        entityID="https://accounts.google.com/o/saml2?idpid=C01example">
        <md:IDPSSODescriptor
          WantAuthnRequestsSigned="false"
          protocolSupportEnumeration="urn:oasis:names:tc:SAML:2.0:protocol">
          <md:KeyDescriptor use="signing">
            <ds:KeyInfo xmlns:ds="http://www.w3.org/2000/09/xmldsig#">
              <ds:X509Data>
                <ds:X509Certificate>MIIDdTCCAl2gAwIBAgILBAAAAAABFUtaw5QwDQYJKoZIhvcNAQEFBQAwVzELMAkGA1UEBhMCQkUx
    GTAXBgNVBAoTEEdsb2JhbFNpZ24gbnYtc2ExEDAOBgNVBAsTB1Jvb3QgQ0ExGzAZBgNVBAMTEkds
    b2JhbFNpZ24gUm9vdCBDQTAeFw05ODA5MDExMjAwMDBaFw0yODAxMjgxMjAwMDBaMFcxCzAJBgNV</ds:X509Certificate>
              </ds:X509Data>
            </ds:KeyInfo>
          </md:KeyDescriptor>
          <md:NameIDFormat>urn:oasis:names:tc:SAML:1.1:nameid-format:emailAddress</md:NameIDFormat>
          <md:SingleSignOnService
            Binding="urn:oasis:names:tc:SAML:2.0:bindings:HTTP-POST"
            Location="https://accounts.google.com/o/saml2/idp?idpid=C01example"/>
          <md:SingleSignOnService
            Binding="urn:oasis:names:tc:SAML:2.0:bindings:HTTP-Redirect"
            Location="https://accounts.google.com/o/saml2/idp?idpid=C01example"/>
        </md:IDPSSODescriptor>
      </md:EntityDescriptor>
    XML
  end

  let(:metadata_without_slo) do
    google_workspace_metadata # Google Workspace metadata typically has no SLO
  end

  describe '#parse' do
    it 'parses Google Workspace metadata XML correctly' do
      result = described_class.new(google_workspace_metadata).parse

      expect(result[:idp_sso_target_url]).to eq('https://accounts.google.com/o/saml2/idp?idpid=C01example')
      expect(result[:idp_cert]).to be_present
    end

    it 'extracts all expected fields' do
      result = described_class.new(google_workspace_metadata).parse

      expect(result).to have_key(:idp_sso_target_url)
      expect(result).to have_key(:idp_cert)
      expect(result).to have_key(:name_identifier_format)
      expect(result).to have_key(:idp_slo_target_url)
      expect(result).to have_key(:idp_cert_fingerprint)
    end

    it 'handles metadata without SLO URL' do
      result = described_class.new(metadata_without_slo).parse
      expect(result[:idp_slo_target_url]).to be_nil
    end

    it 'rejects invalid XML gracefully' do
      expect {
        described_class.new('not valid xml at all <>><').parse
      }.to raise_error(StandardError)
    end

    it 'rejects empty string' do
      expect {
        described_class.new('').parse
      }.to raise_error(StandardError)
    end
  end
end
