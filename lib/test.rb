require 'open3'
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
    @home = root
    @peer = 'peer'
    @folder = 'test'
    Dir.mkdir(File.join(root, @peer))
    check_migration
    @selection = 'Pictures/A'
    @index_id = (1 << 64) - 1
    @payload = 'first'
    records = ['Pictures/A', 'Pictures/B'].flat_map do |path|
      [encode(1 => path, 2 => 1), file(path)]
    end
    update(encode(1 => @folder, 2 => records, 3 => 4), true)
    raise unless @db.get_first_value("SELECT count(*) FROM files WHERE typeof(parent) != 'text' OR typeof(name) != 'text'").zero?
    @command = 'ls'
    @selection = ''.b
    raise unless selected_entries.empty? # fixture has no explicit Pictures entry
    @selection = 'Pictures'
    raise unless selected_entries.keys.sort == %w[Pictures/A Pictures/B]
    @selection = 'Pictures/A'
    raise unless selected_entries.keys.sort == %w[Pictures/A Pictures/A/file]
    check_completion(root)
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
    check_updates
    puts 'Checks passed'
  ensure
    @db&.close
  end

  def check_migration
    db = SQLite3::Database.new(cache_path)
    db.execute('CREATE TABLE files (parent BLOB, name BLOB, kind INTEGER, body BLOB, PRIMARY KEY(parent, name)) WITHOUT ROWID')
    db.execute('INSERT INTO files VALUES (?, ?, 1, ?)', ['Café'.b, '旅行'.b, 'data'.b])
    db.close
    open_database(cache_path)
    @command = 'ls'
    @selection = 'Café'.b
    raise unless selected_entries.keys == ['Café/旅行'.b]
    raise unless @db.get_first_row('SELECT typeof(parent), typeof(name), typeof(body) FROM files') == %w[text text blob]
  end

  def check_updates
    @selection = 'Pictures/B'
    deleted = encode(1 => 'Pictures/B/file', 6 => 1)
    # A bad record must roll back both the preceding delete and the checkpoint.
    begin
      update(encode(1 => @folder, 2 => [deleted, ''.b], 3 => 6, 4 => 5), false)
      raise 'Accepted malformed record'
    rescue KeyError
      raise unless selected_entries.key?('Pictures/B/file')
      raise unless @db.get_first_value('SELECT sequence FROM checkpoint') == 5
    end
    update(encode(1 => @folder, 2 => [deleted, file('Pictures/B2')], 3 => 6, 4 => 5), false)
    raise unless selected_entries.keys == ['Pictures/B']
    update(encode(1 => @folder, 2 => file('New'), 3 => 1), true)
    raise unless selected_entries.empty?
  end

  def check_completion(home)
    cli = File.expand_path('../bin/stget', __dir__)
    cfg = {default_device: 'main', devices: [{name: 'main', peer: 'peer'}]}
    File.write(File.join(home, 'config.json'), JSON.generate(cfg))
    @db.close
    open_database(cache_path)
    raise unless @index_id == (1 << 64) - 1 && @sequence == 4
    complete = lambda do |*args|
      out, err, status = Open3.capture3({'STGET_HOME' => home}, cli, '__complete', *args)
      raise err unless status.success?
      out.lines.map(&:chomp)
    end
    raise unless complete.call('--device', 'ma') == ['main']
    raise unless complete.call('ls', 'test/Pictures/') == %w[test/Pictures/A/ test/Pictures/B/]
    raise unless complete.call('get', 'test', 'Pictures/A/f') == ['Pictures/A/file']
    raise unless complete.call('ls', 'test', 'Pictures/A/f').empty?
  end

  def file(path)
    block = encode(2 => @payload.size, 3 => Digest::SHA256.digest(@payload))
    encode(1 => path + '/file', 3 => @payload.size, 16 => block)
  end
end

Dir.mktmpdir { |root| Check.new.run(root) }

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
  File.write(File.join(home, 'config.json'), JSON.generate(default_device: 'main', devices: [{name: 'main', peer: 'peer'}, {name: 'backup', peer: 'second'}]))
  %w[peer second].each { |id| Dir.mkdir(File.join(home, id)) }
  cache = File.join(home, 'peer', 'test.sqlite3')
  other = File.join(home, 'peer', 'other.sqlite3')
  backup = File.join(home, 'second', 'test.sqlite3')
  File.write(backup, 'backup')
  paths = [cache, cache + '-journal']
  (paths + [other]).each { |path| File.write(path, 'fixture') }
  invoke = lambda do |action, *options|
    out, err, status = Open3.capture3({'STGET_HOME' => home}, cli, *options, 'cache', action, 'test')
    raise err unless status.success?
    out
  end
  _, _, status = Open3.capture3({'STGET_HOME' => home}, cli, 'cache', 'clear', '../test')
  raise if status.success?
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
  config = File.join(home, 'config.json')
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
