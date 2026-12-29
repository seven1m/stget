# Wire format for Syncthing's Block Exchange Protocol v1.
require 'openssl'
require 'socket'
require 'digest'

module BEP
  MAX = 32 << 20

  def varint(n)
    raise 'Negative integer' if n.negative?
    bytes = ''.b
    while n >= 128
      bytes << (128 | (n & 127))
      n >>= 7
    end
    bytes << n
  end

  def encode(fields)
    fields.map do |key, value|
      Array(value).map do |v|
        if v.is_a?(Integer)
          varint(key * 8) + varint(v)
        else
          varint(key * 8 + 2) + varint(v.bytesize) + v.b
        end
      end.join
    end.join.b
  end

  def number(data, pos)
    n = shift = 0
    loop do
      byte = data.getbyte(pos)
      raise 'Malformed varint' unless byte && shift < 70
      pos += 1
      n |= (byte & 127) << shift
      return n, pos if byte < 128
      shift += 7
    end
  end

  def decode(data, repeated = [])
    out = {}
    repeated.each { |k| out[k] = [] }
    i = 0
    while i < data.bytesize
      tag, i = number(data, i)
      key = tag >> 3
      case tag & 7
      when 0
        value, i = number(data, i)
      when 2
        length, i = number(data, i)
        value = data.byteslice(i, length)
        i += length
      when 1, 5
        i += (tag & 7) == 1 ? 8 : 4
        next
      else
        raise 'Invalid protobuf field'
      end
      raise 'Truncated field' if i > data.bytesize
      repeated.include?(key) ? out[key] << value : out[key] = value
    end
    out
  end

  # LZ4 block preceded by the uncompressed size in network byte order.
  def inflate(data)
    size = data.unpack1('N')
    raise 'Oversize LZ4 block' if size > MAX
    output = String.new(capacity: size, encoding: Encoding::BINARY)
    i = 4
    length = lambda do |n|
      if n == 15
        loop do
          extra = data.getbyte(i)
          i += 1
          n += extra
          break if extra < 255
        end
      end
      n
    end
    while i < data.bytesize
      token = data.getbyte(i)
      i += 1
      n = length.call(token >> 4)
      output << data.byteslice(i, n)
      i += n
      break if i == data.bytesize
      offset = data.getbyte(i) + 256 * data.getbyte(i + 1)
      i += 2
      n = 4 + length.call(token & 15)
      raise 'Invalid LZ4 match' unless offset.between?(1, output.bytesize) && output.bytesize + n <= size
      chunk = output.byteslice(-offset, [offset, n].min)
      output << (n <= offset ? chunk : (chunk * ((n + offset - 1) / offset)).byteslice(0, n))
    end
    raise 'Bad LZ4 size' unless output.bytesize == size
    output
  end

  def read_exact(n)
    raise 'Oversize message' if n > MAX
    data = @socket.read(n)
    raise EOFError, 'Peer disconnected' unless data && data.bytesize == n
    data
  end

  def send_frame(type, fields)
    header = encode(1 => type)
    body = encode(fields)
    @socket.write([header.size].pack('n') + header + [body.size].pack('N') + body)
  end

  def frame
    h = decode(read_exact(read_exact(2).unpack1('n')))
    body = read_exact(read_exact(4).unpack1('N'))
    body = inflate(body) if h[2] == 1
    [h.fetch(1, 0), body]
  end

  def device_id(cert)
    raw = Digest::SHA256.digest(cert.to_der)
    format_device_id((raw.unpack1('B*') + '0000').scan(/...../).map { |b| b.to_i(2) })
  end

  ALPHABET = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ234567'

  def format_device_id(digits)
    groups = digits.each_slice(13).map do |group|
      sum = group.each_with_index.sum do |v, i|
        product = v * (i.odd? ? 2 : 1)
        product / 32 + product % 32
      end
      (group + [-sum % 32]).map { |v| ALPHABET[v] }.join
    end
    groups.join.scan(/.{7}/).join('-')
  end

  def connect
    ctx = OpenSSL::SSL::SSLContext.new
    ctx.min_version = OpenSSL::SSL::TLS1_2_VERSION
    ctx.cert = OpenSSL::X509::Certificate.new(File.read("#{@home}/cert.pem"))
    ctx.key = OpenSSL::PKey.read(File.read("#{@home}/key.pem"))
    ctx.alpn_protocols = ['bep/1.0']
    tcp = Socket.tcp(@host, @port, connect_timeout: 10)
    @socket = OpenSSL::SSL::SSLSocket.new(tcp, ctx)
    @socket.sync_close = true
    @socket.connect
    cert = @socket.peer_cert
    raise 'Unexpected peer certificate' unless device_id(cert) == @peer
    @remote = Digest::SHA256.digest(cert.to_der)
    @me = Digest::SHA256.digest(ctx.cert.to_der)
    hello = encode(1 => Socket.gethostname, 2 => 'stget', 3 => '1', 4 => 1,
                   5 => Process.clock_gettime(Process::CLOCK_REALTIME, :nanosecond))
    @socket.write([0x2EA7D90B, hello.size].pack('Nn') + hello)
    magic, len = read_exact(6).unpack('Nn')
    raise 'Invalid Syncthing hello' unless magic == 0x2EA7D90B
    warn "Connected to #{decode(read_exact(len))[1]} (verified device ID)"
  end
end
