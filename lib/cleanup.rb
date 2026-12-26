require 'tempfile'

module Cleanup
  def clean(all:)
    raise 'Expected an absolute download root' unless @root.start_with?('/')
    raise 'Refusing a symlinked download root' if File.symlink?(@root)
    cache = cache_path
    count = prune_manifest(cache + '.files')
    puts "Removed #{count} stale file records"
    remove_legacy
    if all
      %w[.json .json.tmp].each { |suffix| remove_metadata(cache + suffix) }
      remove_metadata(cache)
      puts 'Remote index cleared'
    end
  end

  def prune_manifest(path)
    return 0 unless File.file?(path)
    raise 'Refusing symlinked manifest' if File.symlink?(path)
    records = JSON.parse(File.read(path))
    before = records.size
    records.delete_if do |name, _|
      validate(name)
      begin
        File.lstat(File.join(@root, name))
        false
      rescue Errno::ENOENT, Errno::ENOTDIR
        true
      end
    end
    if records.size != before
      Tempfile.create('manifest', @home) do |tmp|
        tmp.write(JSON.generate(records))
        tmp.flush
        tmp.fsync
        File.rename(tmp.path, path)
      end
    end
    before - records.size
  end

  def remove_metadata(path)
    return unless File.file?(path) && !File.symlink?(path)
    File.unlink(path)
    puts "Removed #{File.basename(path)}"
  end

  def remove_legacy
    selection = File.join(@home, 'selection.json')
    if File.file?(selection) && !File.symlink?(selection)
      root, pattern = JSON.parse(File.read(selection))
      remove_markers(pattern) if root == @root
    end
    db = File.join(@home, 'index-v0.14.0.db')
    if File.directory?(db) && !File.symlink?(db)
      FileUtils.remove_entry(db)
      puts "Removed #{File.basename(db)}"
    end
    %w[config.xml https-cert.pem https-key.pem last.log temporary-pattern selection.json].each do |name|
      remove_metadata(File.join(@home, name))
    end
  end

  # Only remove files matching the old wrapper's generated rules and marker.
  def remove_markers(pattern)
    ignore = File.join(@root, '.stignore')
    if pattern.match?(%r{\A!/[^\n]+\n\*\*\n\z}) && File.file?(ignore) &&
       !File.symlink?(ignore) && File.binread(ignore) == pattern.b
      remove_metadata(ignore)
    end
    marker = File.join(@root, '.stfolder')
    return unless File.directory?(marker) && !File.symlink?(marker)
    Dir.children(marker).each do |name|
      next unless name.match?(/\Asyncthing-folder-[a-f0-9]+\.txt\z/)
      path = File.join(marker, name)
      next unless File.file?(path) && !File.symlink?(path)
      lines = File.readlines(path, chomp: true)
      remove_metadata(path) if lines.first == '# This directory is a Syncthing folder marker.' &&
                               lines.include?("folderID: #{@folder}")
    end
    Dir.rmdir(marker) if Dir.empty?(marker)
  end
end
