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
    raise if File.exist?(root + '/B')
    @selection = 'Pictures/B'
    transfer(selected_entries)
    @payload = 'second'
    update(encode(1 => @folder, 2 => file(@selection), 3 => 5, 4 => 4), false)
    transfer(selected_entries)
    raise unless File.read(root + '/A/file') == 'first'
    target = root + '/B/file'
    raise unless File.read(target) == 'second'
    File.write(target, 'local')
    transfer(selected_entries)
    raise unless File.read(target) == 'second'
    @selection = 'Pictures/B/file'
    @root = root + '/single'
    transfer(selected_entries)
    raise unless File.read(@root + '/file') == 'second'
    raise unless Dir.glob(root + '/**/*.files*').empty?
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

require 'open3'
Dir.mktmpdir do |home|
  cli = File.expand_path('../bin/stget', __dir__)
  [%w[--device], %w[--device backup], %w[get], ['get', ''], %w[get a b], %w[get test/Pictures], %w[ls test/Pictures extra], %w[get test/Pictures extra dest], %w[test cache], %w[test cache clear extra], %w[test clean], %w[test get Pictures], %w[ls], %w[test ls], %w[test get Pictures dest], %w[test cache status], %w[cache clear], %w[cache bad test], %w[--folder test ls]].each do |args|
    _, error, status = Open3.capture3({'STGET_HOME' => home}, cli, *args)
    raise "Expected usage error for #{args.inspect}" unless !status.success? && error.include?('stget get FOLDER_ID PATH DEST_DIR')
  end
  raise 'Invalid arguments accessed profile' unless Dir.empty?(home)
end

Dir.mktmpdir do |home|
  cli = File.expand_path('../bin/stget', __dir__)
  File.write(File.join(home, 'native.json'), JSON.generate(default_device: 'main', devices: [{name: 'main', peer: 'peer'}, {name: 'backup', peer: 'second'}]))
  cache = File.join(home, Digest::SHA256.hexdigest('peer/test') + '.idx')
  other = File.join(home, Digest::SHA256.hexdigest('peer/other') + '.idx')
  backup = File.join(home, Digest::SHA256.hexdigest('second/test') + '.idx')
  File.write(backup, 'backup')
  paths = [cache, cache + '.json', cache + '.json.tmp']
  (paths + [other]).each { |path| File.write(path, 'fixture') }
  invoke = lambda do |action, *options|
    out, err, status = Open3.capture3({'STGET_HOME' => home}, cli, *options, 'cache', action, 'test')
    raise err unless status.success?
    out
  end
  bytes = paths.sum { |path| File.stat(path).blocks * 512 }
  raise unless invoke.call('status').include?("(#{bytes} bytes)")
  _, error, status = Open3.capture3({'STGET_HOME' => home}, cli, '--device', 'unknown', 'cache', 'clear', 'test')
  raise unless !status.success? && error.include?('Unknown device')
  raise unless invoke.call('clear', '--device', 'backup').include?('cleared index')
  raise if File.exist?(backup)
  raise unless invoke.call('status').include?("(#{bytes} bytes)")
  raise unless invoke.call('clear').include?('cleared index')
  raise if paths.any? { |path| File.exist?(path) }
  raise unless File.read(other) == 'fixture'
  %w[status clear].each { |action| raise unless invoke.call(action).include?('0 bytes') }
end

Dir.mktmpdir do |home|
  cli = File.expand_path('../bin/stget', __dir__)
  run = lambda do |*args, success: true|
    out, err, status = Open3.capture3({'STGET_HOME' => home}, cli, *args)
    raise "#{args.inspect}: #{err}" unless status.success? == success
    out.strip
  end
  id = run.call('id')
  run.call('device', 'add', 'main', 'localhost', id)
  run.call('device', 'add', 'backup', '::1', id, '22001')
  config = File.join(home, 'native.json')
  cfg = JSON.parse(File.read(config))
  raise unless cfg['default_device'] == 'main' && cfg['devices'].none? { |entry| entry.key?('default') }
  File.write(config, JSON.generate(cfg.merge('default_device' => 'missing')))
  run.call('device', 'list', success: false)
  File.write(config, JSON.generate(cfg))
  run.call('device', 'default', 'backup')
  run.call('device', 'default', 'unknown', success: false)
  raise unless JSON.parse(File.read(config)) == cfg.merge('default_device' => 'backup')
  raise unless run.call('device', 'list').include?('backup (default)')
  run.call('device', 'remove', 'backup', success: false)
  run.call('device', 'default', 'main')
  listing = run.call('device', 'list')
  raise unless run.call('device', 'ls') == listing
  expected = <<~TABLE
    NAME            HOST       PORT   DEVICE ID
    main (default)  localhost  22000  #{id}
    backup          ::1        22001  #{id}
  TABLE
  raise listing unless listing == expected.strip
  run.call('device', 'add', 'backup', 'other', id, success: false)
  run.call('device', 'add', 'bad', 'other', id[0...-1] + (id.end_with?('A') ? 'B' : 'A'), success: false)
  run.call('device', 'remove', 'main', success: false)
  raise unless run.call('device', 'list') == listing
  run.call('device', 'remove', 'backup')
  raise if run.call('device', 'list').include?('backup')
  raise unless run.call('id') == id
end
