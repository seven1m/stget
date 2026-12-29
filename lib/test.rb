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
  [%w[get], ['get', ''], %w[get a b], %w[test cache], %w[test cache clear extra], %w[test clean], %w[test get Pictures], %w[ls], %w[ls Pictures], %w[--folder test ls]].each do |args|
    _, error, status = Open3.capture3({'STGET_HOME' => home}, cli, *args)
    raise "Expected usage error for #{args.inspect}" unless !status.success? && error.include?('stget FOLDER_ID get PATH DEST_DIR')
  end
  raise 'Invalid arguments accessed profile' unless Dir.empty?(home)
end

Dir.mktmpdir do |home|
  cli = File.expand_path('../bin/stget', __dir__)
  File.write(File.join(home, 'native.json'), JSON.generate(peer: 'peer'))
  cache = File.join(home, Digest::SHA256.hexdigest('peer/test') + '.idx')
  other = File.join(home, Digest::SHA256.hexdigest('peer/other') + '.idx')
  paths = [cache, cache + '.json', cache + '.json.tmp']
  (paths + [other]).each { |path| File.write(path, 'fixture') }
  invoke = lambda do |action|
    out, err, status = Open3.capture3({'STGET_HOME' => home}, cli, 'test', 'cache', action)
    raise err unless status.success?
    out
  end
  bytes = paths.sum { |path| File.stat(path).blocks * 512 }
  raise unless invoke.call('status').include?("(#{bytes} bytes)")
  raise unless invoke.call('clear').include?('cleared index')
  raise if paths.any? { |path| File.exist?(path) }
  raise unless File.read(other) == 'fixture'
  %w[status clear].each { |action| raise unless invoke.call(action).include?('0 bytes') }
end
