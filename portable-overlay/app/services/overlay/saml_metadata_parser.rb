# frozen_string_literal: true

module Overlay
  class SamlMetadataParser
    SAML_MD_NS = 'urn:oasis:names:tc:SAML:2.0:metadata'
    XMLDSIG_NS = 'http://www.w3.org/2000/09/xmldsig#'

    def initialize(metadata_xml)
      @xml = metadata_xml
    end

    def parse
      raise ArgumentError, 'Metadata XML is blank' if @xml.blank?

      # strict: reject malformed XML. nonet: never fetch external resources over the
      # network (blocks XXE/SSRF via external DTDs/entities). NOENT is left OFF, so
      # entity references are never substituted/expanded — defense in depth on untrusted
      # IdP metadata uploads.
      doc = Nokogiri::XML(@xml) { |config| config.strict.nonet }
      raise ArgumentError, 'Invalid SAML metadata XML' if doc.root.nil?

      sso_node = doc.at_xpath('//md:SingleSignOnService[@Binding="urn:oasis:names:tc:SAML:2.0:bindings:HTTP-POST"]',
                              'md' => SAML_MD_NS) ||
                 doc.at_xpath('//md:SingleSignOnService[@Binding="urn:oasis:names:tc:SAML:2.0:bindings:HTTP-Redirect"]',
                              'md' => SAML_MD_NS)

      slo_node = doc.at_xpath('//md:SingleLogoutService', 'md' => SAML_MD_NS)

      cert_node = doc.at_xpath('//md:KeyDescriptor/ds:KeyInfo/ds:X509Data/ds:X509Certificate',
                               'md' => SAML_MD_NS, 'ds' => XMLDSIG_NS)

      name_id_node = doc.at_xpath('//md:NameIDFormat', 'md' => SAML_MD_NS)

      cert_text = cert_node&.text&.strip
      fingerprint = if cert_text.present?
                      der = Base64.decode64(cert_text)
                      OpenSSL::Digest::SHA256.hexdigest(der).scan(/../).join(':').upcase
                    end

      {
        idp_sso_target_url: sso_node&.[]('Location'),
        idp_slo_target_url: slo_node&.[]('Location'),
        idp_cert: cert_text,
        idp_cert_fingerprint: fingerprint,
        name_identifier_format: name_id_node&.text
      }
    end
  end
end
