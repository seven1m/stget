require_relative 'sqlite_index'

module Index
  include SQLiteIndex

  def cache_path
    [@peer, @folder].each do |id|
      raise 'Invalid cache ID' unless id.match?(/\A[a-zA-Z0-9_.-]+\z/) && !%w[. ..].include?(id)
    end
    directory = File.join(@home, @peer)
    path = File.join(directory, @folder + '.sqlite3')
    raise 'Refusing symlinked cache' if File.symlink?(directory) || File.symlink?(path)
    path
  end

  def manage_cache(action)
    cache = cache_path
    paths = [cache + '-journal', cache]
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
    path = cache_path
    FileUtils.mkdir_p(File.dirname(path))
    open_database(path)
    devices = [encode(1 => @me, 4 => 1), encode(1 => @remote, 4 => 1, 6 => @sequence, 8 => @index_id)]
    send_frame(0, 1 => encode(1 => @folder, 6 => 1, 16 => devices))
    share = cluster_folders.find { |d| d[1] == @folder }
    raise 'Folder unavailable or paused' unless share && share.fetch(7, 0).zero?
    peer = share[16].map { |d| decode(d) }.find { |d| d[1] == @remote }
    @maximum = peer.fetch(6, 0)
    id = peer.fetch(8)
    if id != @index_id || @sequence > @maximum
      @index_id = id
      @db.transaction { reset_database }
      @sequence = 0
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
end
