# Append only complete index batches. The checkpoint commits the byte length.
module Index
  def checkpoint
    path = @cache + '.json'
    File.write(path + '.tmp', JSON.generate([@index_id, @sequence, @io.pos]))
    File.rename(path + '.tmp', path)
  end

  def update(body, full)
    batch = decode(body, [2])
    raise 'Unexpected folder' unless batch[1] == @folder
    if full
      File.unlink(@cache + '.json') if File.exist?(@cache + '.json')
      @io.truncate(0)
      @io.rewind
      @sequence = 0
    end
    raise 'Missing index batch' unless batch.fetch(4, 0) == @sequence
    @sequence = batch.fetch(3, 0)
    @io.write([body.size].pack('N'), body)
    @io.flush
    checkpoint
    warn "Index #{@sequence}/#{@maximum}" if ENV['SYNC_DEBUG']
  end

  def cache_path
    File.join(@home, Digest::SHA256.hexdigest(@peer + '/' + @folder) + '.idx')
  end

  def manage_cache(action)
    cache = cache_path
    paths = [cache + '.json.tmp', cache + '.json', cache]
    files = paths.select { |path| File.file?(path) && !File.symlink?(path) }
    if files.empty?
      puts "#{@folder}: no cached index (0 bytes)"
      return
    end
    bytes = files.sum { |path| File.stat(path).blocks * 512 }
    if action == 'clear'
      files.each { |path| File.unlink(path) }
      puts "#{@folder}: cleared index (#{bytes} bytes)"
    else
      puts format('%s: %.2f MiB (%d bytes) on disk', @folder, bytes.fdiv(1 << 20), bytes)
    end
  end

  def cluster_folders
    type, body = frame
    raise 'Expected cluster config' unless type.zero?
    decode(body, [1])[1].map { |raw| decode(raw, [16]) }
  end

  def index
    @cache = cache_path
    @io = File.open(@cache, File::RDWR | File::CREAT)
    @index_id = @sequence = length = 0
    if File.file?(@cache + '.json')
      @index_id, @sequence, length = JSON.parse(File.read(@cache + '.json'))
      @index_id = @sequence = length = 0 if length > @io.size
    end
    @io.truncate(length)
    @io.seek(length)
    devices = [encode(1 => @me, 4 => 1), encode(1 => @remote, 4 => 1, 6 => @sequence, 8 => @index_id)]
    send_frame(0, 1 => encode(1 => @folder, 6 => 1, 16 => devices))
    share = cluster_folders.find { |d| d[1] == @folder }
    raise 'Folder unavailable or paused' unless share && share.fetch(7, 0).zero?
    peer = share[16].map { |d| decode(d) }.find { |d| d[1] == @remote }
    @maximum = peer.fetch(6, 0)
    id = peer.fetch(8)
    if id != @index_id || @sequence > @maximum
      @index_id = id
      @sequence = 0
      @io.rewind
      @io.truncate(0)
      checkpoint
    end
    warn "Updating index from #{@sequence} to #{@maximum}" if @sequence < @maximum
    ping = Time.now
    while @sequence < @maximum
      type, body = frame
      handle(type, body)
      if Time.now - ping > 20
        send_frame(6, {})
        ping = Time.now
      end
    end
    selected_entries
  end

  def handle(type, body)
    case type
    when 1, 2 then update(body, type == 1)
    when 3 then send_frame(4, 1 => decode(body).fetch(1, 0), 3 => 2)
    when 7 then raise "Peer closed connection: #{decode(body)[1]}"
    end
  end

  def selected_entries
    files = {}
    prefix = @selection.empty? ? ''.b : @selection + '/'
    listing = @command == 'ls'
    @io.rewind
    while (header = @io.read(4))
      body = @io.read(header.unpack1('N'))
      next unless body.include?(@selection)
      decode(body, [2])[2].each do |raw|
        next unless raw.include?(@selection)
        # FileInfo normally starts with its name. Skip unrelated subtrees
        # before decoding potentially large block lists.
        if raw.getbyte(0) == 10
          length, start = number(raw, 1)
          name = raw.byteslice(start, length)
        else
          name = decode(raw).fetch(1)
        end
        next unless name == @selection || name.start_with?(prefix)
        next if listing && name.index('/', prefix.bytesize)
        info = decode(raw, [16])
        if info[6] == 1 || info[7] == 1
          files.delete(name)
        else
          files[name] = info
        end
      end
    end
    files
  end
end
