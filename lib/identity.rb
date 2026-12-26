module Identity
  def print_identity
    cert_path = "#{@home}/cert.pem"
    key_path = "#{@home}/key.pem"
    unless File.exist?(cert_path) || File.exist?(key_path)
      key = OpenSSL::PKey::EC.generate('prime256v1')
      cert = OpenSSL::X509::Certificate.new
      cert.version = 2
      cert.serial = OpenSSL::BN.rand(128).to_i
      cert.subject = cert.issuer = OpenSSL::X509::Name.parse('/CN=syncthing')
      cert.public_key = key
      cert.not_before = Time.now - 3600
      cert.not_after = Time.now + 10 * 366 * 86400
      cert.sign(key, OpenSSL::Digest.new('SHA256'))
      File.open(key_path, 'wx') { |f| f.write(key.to_pem) }
      File.open(cert_path, 'wx') { |f| f.write(cert.to_pem) }
    end
    puts device_id(OpenSSL::X509::Certificate.new(File.read(cert_path)))
  end
end
