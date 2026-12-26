require 'tempfile'

module Transfer
  def validate(name)
    raise 'Expected a relative path within the share' if name.empty? || name.include?("\0") ||
      name.split('/', -1).any? { |s| ['', '.', '..', '.stfolder', '.stignore', '.stversions'].include?(s) }
  end

  def block_data(name, block, number)
    @request_id = (@request_id || 0) + 1
    send_frame(3, 1 => @request_id, 2 => @folder, 3 => name, 4 => block.fetch(1, 0),
               5 => block.fetch(2), 6 => block.fetch(3), 9 => number)
    loop do
      type, body = frame
      unless type == 4
        handle(type, body)
        next
      end
      response = decode(body)
      raise 'Unexpected response ID' unless response[1] == @request_id
      raise "Peer cannot serve #{name}, retry the download" unless response.fetch(3, 0).zero?
      data = response.fetch(2, ''.b)
      raise "Corrupt block in #{name}" unless matches?(data, block)
      return data
    end
  end

  def matches?(data, block)
    data && data.bytesize == block.fetch(2, 0) && Digest::SHA256.digest(data) == block.fetch(3)
  end

  def directory(relative)
    path = @root.b
    relative.split('/').each do |part|
      path = File.join(path, part)
      raise "Refusing symlink #{path}" if File.symlink?(path)
      Dir.mkdir(path) unless File.directory?(path)
    end
    path
  end

  def download(name, info)
    path = File.join(@root.b, name.b)
    directory(File.dirname(name.b)) if name.include?('/')
    raise "Unsafe destination #{path}" if File.symlink?(path) || (File.exist?(path) && !File.file?(path))
    size = info.fetch(3, 0)
    offset = 0
    blocks = info[16].map do |raw|
      block = decode(raw)
      raise "Invalid block offset for #{name}" unless block.fetch(1, 0) == offset
      count = block.fetch(2, 0)
      raise 'Invalid block length' unless count.between?(0, 16 << 20)
      offset += count
      block
    end
    raise "Invalid file length for #{name}" unless offset == size
    old = File.open(path, File::RDONLY | File::NOFOLLOW) if File.exist?(path)
    digest = Digest::SHA256.new
    if old && old.size == size && blocks.all? { |b|
         data = old.read(b.fetch(2, 0))
         digest << data if data
         matches?(data, b)
       }
      @known[name] = digest.hexdigest
      return false
    end
    if old && @known[name] != Digest::SHA256.file(path).hexdigest
      raise "Local changes preserved at #{path}. Move the file aside to download the remote version."
    end
    digest.reset
    puts "Downloading #{name}"
    Tempfile.create(['.stget-', '.tmp'], File.dirname(path)) do |tmp|
      tmp.binmode
      blocks.each_with_index do |block, i|
        old&.seek(block.fetch(1, 0))
        data = old&.read(block.fetch(2, 0))
        data = ''.b if size.zero?
        data = block_data(name, block, i) unless matches?(data, block)
        digest << data
        tmp.write(data)
      end
      tmp.flush
      tmp.fsync
      if info[5]
        modified = Time.at(info[5], info.fetch(11, 0), :nanosecond)
        File.utime(modified, modified, tmp.path)
      end
      File.rename(tmp.path, path)
    end
    @known[name] = digest.hexdigest
    true
  ensure
    old&.close
  end

  def transfer(entries)
    raise "Directory not found: #{@selection}" unless entries.dig(@selection, 2) == 1
    raise 'Expected an absolute destination' unless @root.start_with?('/')
    Dir.mkdir(@root) unless File.directory?(@root)
    raise 'Destination root is a symlink' if File.symlink?(@root)
    manifest = @cache + '.files'
    @known = File.exist?(manifest) ? JSON.parse(File.read(manifest)) : {}
    total = changed = 0
    entries.each do |name, info|
      name = name.dup.force_encoding(Encoding::UTF_8)
      raise "Invalid filename" unless name.valid_encoding?
      validate(name)
      case info.fetch(2, 0)
      when 1 then directory(name.b)
      when 0
        total += 1
        changed += 1 if download(name, info)
      else
        raise "Unsupported symlink: #{name}"
      end
    end
    File.write(manifest + '.tmp', JSON.generate(@known))
    File.rename(manifest + '.tmp', manifest)
    puts "Verified #{total} files, downloaded #{changed}"
  end
end
