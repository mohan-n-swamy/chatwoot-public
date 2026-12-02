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
                <ds:X509Certificate>MIIDHzCCAgegAwIBAgIUC3tXCfi0Ik0NRvcM2JeGeZGs+Q8wDQYJKoZIhvcNAQELBQAwHzEdMBsGA1UEAwwUdGVzdC1pZHAuZXhhbXBsZS5jb20wHhcNMjYwNDEzMTcwNzE3WhcNMjcwNDEzMTcwNzE3WjAfMR0wGwYDVQQDDBR0ZXN0LWlkcC5leGFtcGxlLmNvbTCCASIwDQYJKoZIhvcNAQEBBQADggEPADCCAQoCggEBALZmg2LlxgKUBkz/DFHvqlnvKWMBR5u+8BS0UrPirEidls17laZglHCywStqWSeY1CENTwDwR7TMSBF7UJPg1Of4Jw+f/foPB+l2O7vBc6Jz/+gPDQD9FldryfoLGvr3CXtyTeGGnn3I9G/3oidWERnGtZnSBbWKZ92llCT4y3lAzzzeLlrUkzqrQUHwsjYcLUfhj7xIH/SHAWUWgQll0nO0Jn6uibsjVsZ+MclsCD+T2ATcsG9FT0DhtRU3Dlvx0Sz4xWwnMcABh23WBMu8PziMJMXrBGM/qeQll8JrJXLJ/7/WN7wkTyhcoFB8idO6hUTPsnD0uAQsdLhrH107ClkCAwEAAaNTMFEwHQYDVR0OBBYEFBu4/MDkO8jQTiD/16R8yHS54ZSJMB8GA1UdIwQYMBaAFBu4/MDkO8jQTiD/16R8yHS54ZSJMA8GA1UdEwEB/wQFMAMBAf8wDQYJKoZIhvcNAQELBQADggEBAEeQIxo8TX468cetvMpAjHC0yJ4C4mddOBSLkGILxxuXO34tEQDgX0lAznsHf46Bmh0Orw9KARdZblFhYpcTx2Ah6qhlPxxtERSEKFrlVsOvH/qIxs+YmFZNEG2vwMwSdAhbQ1h2Y4YcZuUzTwn3WZm3z6TSCbnJ8Z0+c+y3K9lbpov9GgzIuoDruPlRhzzRv9uQ+VsJdFPinpmVxZF7BQ+UZ0ivCKJjPp/6RRu8jaQDZd73Vs4FqLPA2dC48YvAV4nT5dSJhmVFw2xDumV9Ow/1Vgy1IzJiGeRK7VAJmQ7y+KwomlAhvX3FFJubuYnZJB+MMmOdSQVV2j+uXAKdC7A=</ds:X509Certificate>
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
