module Completion
  def complete(args)
    current = args.pop.to_s
    device = args.shift(2).last if args.first == '--device' && args.size >= 2
    cfg = load_config
    devices = cfg.fetch('devices')
    names = devices.map { |entry| entry.fetch('name') }
    selected = devices.find { |entry| entry['name'] == (device || cfg['default_device']) }
    @host, @port, @peer = selected.values_at('host', 'port', 'peer') if selected

    choices = case args
              when []
                device ? %w[folders ls get cache] : %w[device folders ls get cache id --device --help --version]
              when ['--device'], %w[device default]
                names
              when %w[device remove]
                names - [cfg['default_device']]
              when ['device']
                %w[ls list add default remove]
              when ['cache']
                %w[status clear]
              when %w[cache status], %w[cache clear]
                folder_ids
              else
                complete_source(args, current)
              end
    choices.each do |value|
      next if value.match?(/[[:cntrl:]]/) || !value.b.start_with?(current.b)
      puts value
    end
  end

  def folder_ids
    return [] unless @peer
    connect
    send_frame(0, {})
    cluster_folders.map { |share| share.fetch(1) }.sort
  ensure
    @socket&.close
  end

  def complete_source(args, current)
    command, source = args
    return [] unless @peer && %w[ls get].include?(command)
    return folder_ids if args.size == 1 && !current.include?('/')
    prefix = ''
    if args.size == 1
      @folder, _, path = current.partition('/')
      prefix = @folder + '/'
    elsif args.size == 2 && !source.include?('/')
      @folder = source
      path = current
    else
      return []
    end
    @command = 'ls'
    @selection = path.rpartition('/').first.b
    validate(@selection) unless @selection.empty?
    return [] unless File.file?(cache_path)
    @db = SQLite3::Database.new(cache_path, readonly: true)
    entries = selected_entries
    entries.delete(@selection)
    entries.keys.sort.map do |name|
      directory = entries[name][2] == 1
      next if command == 'ls' && !directory
      prefix.b + name + (directory ? '/' : '')
    end.compact
  ensure
    @db&.close
  end
end
