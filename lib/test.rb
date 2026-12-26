require 'tmpdir'
require 'json'
require_relative 'bep'
require_relative 'transfer'
require_relative 'index'

class Check
  include BEP
  include Index
  include Transfer

  def block_data(*)
    @payload
  end

  def run(root)
    raise unless inflate([9].pack('N') + "\x32abc\x03\x00".b) == 'abcabcabc'
    @root = root
    @cache = root + '/index'
    @io = File.open(@cache, 'w+b')
    @selection = 'Pictures/A'
    @folder = 'test'
    @index_id = 42
    @payload = 'first'
    records = ['Pictures/A', 'Pictures/B'].flat_map do |path|
      [encode(1 => path, 2 => 1), file(path)]
    end
    update(encode(1 => @folder, 2 => records, 3 => 4), true)
    @command = 'ls'
    @selection = ''.b
    raise unless selected_entries.empty? # fixture has no explicit Pictures entry
    @selection = 'Pictures'
    raise unless selected_entries.keys.sort == %w[Pictures/A Pictures/B]
    @selection = 'Pictures/A'
    raise unless selected_entries.keys.sort == %w[Pictures/A Pictures/A/file]
    raise if File.exist?(root + '/Pictures')
    @command = 'get'
    transfer(selected_entries)
    raise if File.exist?(root + '/Pictures/B')
    @selection = 'Pictures/B'
    transfer(selected_entries)
    @payload = 'second'
    update(encode(1 => @folder, 2 => file(@selection), 3 => 5, 4 => 4), false)
    transfer(selected_entries)
    raise unless File.read(root + '/Pictures/A/file') == 'first'
    target = root + '/Pictures/B/file'
    raise unless File.read(target) == 'second'
    File.write(target, 'local')
    begin
      transfer(selected_entries)
      raise 'Conflict undetected'
    rescue RuntimeError => e
      raise unless e.message.start_with?('Local changes preserved') && File.read(target) == 'local'
    end
    puts 'Checks passed'
  ensure
    @io&.close
  end

  def file(path)
    block = encode(2 => @payload.size, 3 => Digest::SHA256.digest(@payload))
    encode(1 => path + '/file', 3 => @payload.size, 16 => block)
  end
end

Dir.mktmpdir { |root| Check.new.run(root) }

# Exercise both commands offline through the same launcher used by the shell.
require 'fileutils'
Dir.mktmpdir do |home|
  Dir.chdir(home) do
    root = File.join(home, 'downloads')
    FileUtils.mkdir_p('downloads/.stfolder')
    File.write('downloads/keep', 'changed locally')
    File.write('native.json', JSON.generate(root: root, peer: 'peer', folder: 'test'))
    cache = Digest::SHA256.hexdigest('peer/test') + '.idx'
    keep = %w[cert.pem key.pem downloads/keep native.json]
    %w[cert.pem key.pem].each { |name| File.write(name, name) }
    saved = keep.map { |name| File.read(name) }
    pattern = "!/Pictures/A\n**\n"
    File.write('selection.json', JSON.generate([root, pattern]))
    File.write('downloads/.stignore', pattern)
    File.write('downloads/.stfolder/syncthing-folder-abc123.txt',
               "# This directory is a Syncthing folder marker.\nfolderID: test\n")
    Dir.mkdir('index-v0.14.0.db')
    legacy = %w[config.xml https-cert.pem https-key.pem last.log index-v0.14.0.db/CURRENT]
    (legacy + [cache, cache + '.json']).each { |name| File.write(name, 'metadata') }
    manifest = cache + '.files'
    File.write(manifest, JSON.generate('keep' => 'old hash', 'gone/file' => 'stale'))
    invoke = lambda do |*args|
      system({'STGET_HOME' => home}, File.expand_path('../bin/stget', __dir__), 'clean', *args, exception: true)
      raise unless keep.map { |name| File.read(name) } == saved
      raise unless JSON.parse(File.read(manifest)) == {'keep' => 'old hash'}
    end
    invoke.call
    raise if (legacy + %w[selection.json downloads/.stignore downloads/.stfolder index-v0.14.0.db]).any? { |name| File.exist?(name) }
    raise unless File.read(cache) == 'metadata' && File.read(cache + '.json') == 'metadata'
    File.write('downloads/.stignore', 'custom rules')
    File.write('selection.json', JSON.generate([root, pattern]))
    2.times { invoke.call('--all') }
    raise if File.exist?(cache) || File.exist?(cache + '.json')
    raise unless File.read('downloads/.stignore') == 'custom rules'
    puts 'Cleanup checks passed'
  end
end

require 'open3'
Dir.mktmpdir do |home|
  cli = File.expand_path('../bin/stget', __dir__)
  [%w[get], ['get', ''], %w[get a b], %w[sync], %w[sync Pictures]].each do |args|
    _, error, status = Open3.capture3({'STGET_HOME' => home}, cli, *args)
    raise "Expected usage error for #{args.inspect}" unless !status.success? && error.include?('stget get PATH')
  end
  raise 'Invalid arguments accessed profile' unless Dir.empty?(home)
end
