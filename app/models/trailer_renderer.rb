require "open3"

# Turns a TrailerRecipe into an mp4 (and a poster jpg) with one ffmpeg run:
# every segment is its own filter chain, chains are joined with xfade, and the
# synthesized score is muxed in. Results are cached by recipe digest.
class TrailerRenderer
  class Error < StandardError; end

  # Under public/ so the static file server answers Range requests (needed for <video> seeking).
  CACHE = Rails.root.join("public/cache/trailers")
  CLIPS = Rails.root.join("vendor/clips")
  FONTS = Rails.root.join("vendor/fonts")
  SMALL_FONT = "Oswald-Bold.ttf"
  # Layout is designed at 640x360; TRAILER_WIDTH scales everything for weaker servers.
  W = ENV.fetch("TRAILER_WIDTH", "640").to_i.clamp(320, 1280) / 2 * 2
  H = (W * 9 / 16) / 2 * 2
  K = W / 640.0
  PRESET = ENV.fetch("TRAILER_PRESET", "veryfast")
  # ffmpeg sizes decoder, filter and encoder thread pools by the host's cores, not the container's
  # share; on a 512 MB plan that runs out of memory, so cap every pool.
  THREADS = ENV["TRAILER_THREADS"]&.then { [ "-threads", it ] } || []
  GLOBAL_THREADS = ENV["TRAILER_THREADS"]&.then { [ "-filter_threads", it, "-filter_complex_threads", it ] } || []
  NICE = File.executable?("/usr/bin/nice") ? %w[/usr/bin/nice -n 19] : []
  SLOTS = SizedQueue.new(ENV.fetch("TRAILER_CONCURRENCY", "4").to_i.clamp(1, 16))
  # Impatient callers (page requests) get Busy instead of queueing past this, so waiting renders
  # never hold every web server thread.
  MAX_QUEUED = ENV.fetch("TRAILER_QUEUE", "64").to_i
  QUEUE = { size: 0 }
  QUEUE_LOCK = Mutex.new

  class Busy < Error; end
  FPS = TrailerRecipe::FPS
  MAX_TEXT_WIDTH = 580 * K
  # Average glyph width / font size, measured per font; used to wrap long titles.
  GLYPH_WIDTH = {
    "Oswald-Bold.ttf" => 0.47, "RussoOne-Regular.ttf" => 0.66, "Unbounded-Bold.ttf" => 0.78,
    "PlayfairDisplay-Bold.ttf" => 0.58, "Lora-Bold.ttf" => 0.58, "Comfortaa-Bold.ttf" => 0.62,
    "Montserrat-Black.ttf" => 0.74
  }.freeze
  LAYOUT = {
    presents: 0.5, teaser: 0.5, credit: 0.5, overlay: 0.5,
    label: 0.66, name: 0.735, title: 0.42, tagline: 0.63, coming: 0.79
  }.freeze
  DELAY = { tagline: 0.8, coming: 1.3, name: 0.15 }.freeze

  def self.available?
    return @available unless @available.nil?

    @available = system("ffmpeg", "-version", out: File::NULL, err: File::NULL)
  end

  def initialize(recipe, patient: true)
    @recipe = recipe
    @patient = patient
  end

  def self.ready?
    available? && TrailerRecipe.clips.any?
  end

  def self.parallel_renders
    SLOTS.max
  end

  def self.public_url(path)
    "/#{path.relative_path_from(Rails.root.join('public'))}"
  end

  def mp4_path
    cached("mp4") { |out, dir| render_video(out, dir) }
  end

  def poster_path
    cached("jpg") { |out, dir| render_poster(out, dir) }
  end

  private

  def cached(ext)
    path = CACHE.join("#{@recipe.digest}-#{W}.#{ext}")
    return path if path.exist?
    raise Error, "ffmpeg is not installed" unless self.class.available?
    raise Error, "clip pack is empty (run bin/rails clips:fetch)" if TrailerRecipe.clips.empty?

    CACHE.mkpath
    File.open(CACHE.join("#{@recipe.digest}-#{W}.#{ext}.lock"), File::CREAT | File::RDWR) do |lock|
      lock.flock(File::LOCK_EX)
      unless path.exist?
        render_slot do
          Dir.mktmpdir("trailer") do |dir|
            out = File.join(dir, "out.#{ext}")
            yield out, dir
            FileUtils.mv(out, path)
          end
        end
      end
    end
    path
  end

  def render_video(out, dir)
    in_background_process { Soundtrack.new(@recipe).write(File.join(dir, "score.wav")) }
    inputs, chains = segment_chains(@recipe.segments, dir)
    graph = chains + [ joined(@recipe.segments.size), "[joined]#{post(@recipe.duration)}[v]" ]
    ffmpeg(dir, *inputs, "-i", "score.wav", "-filter_complex", graph.join(";"),
           "-map", "[v]", "-map", "#{inputs.count('-i')}:a",
           *THREADS, "-c:v", "libx264", "-preset", PRESET, "-crf", "24", "-pix_fmt", "yuv420p",
           "-c:a", "aac", "-b:a", "128k", "-shortest", "-movflags", "+faststart", out)
  end

  # Freeze frame of the closing title once its animations have settled. Only a few frames
  # around that moment are processed, with timestamps shifted so text animations see the real time.
  def render_poster(out, dir)
    title = @recipe.segments.last
    inputs, chains = segment_chains([ title ], dir, at: (title.duration - 0.4).round(2))
    graph = chains + [ "[s0]#{post(title.duration, fades: false)}[v]" ]
    ffmpeg(dir, *inputs, "-filter_complex", graph.join(";"), "-map", "[v]", "-frames:v", "1", "-q:v", "3", out)
  end

  # Each ffmpeg run holds 50–120 MB; TRAILER_CONCURRENCY keeps a small plan within its memory.
  def render_slot
    QUEUE_LOCK.synchronize do
      raise Busy, "render queue is full" if !@patient && QUEUE[:size] >= MAX_QUEUED
      QUEUE[:size] += 1
    end
    begin
      SLOTS.push(true)
      begin
        yield
      ensure
        SLOTS.pop
      end
    ensure
      QUEUE_LOCK.synchronize { QUEUE[:size] -= 1 }
    end
  end

  # The synthesis is seconds of pure Ruby on a 0.1 CPU plan; in a niced child it cannot starve
  # the web server's threads.
  def in_background_process
    return yield unless Process.respond_to?(:fork) && NICE.any?

    pid = fork do
      Process.setpriority(Process::PRIO_PROCESS, 0, 19)
      yield
      exit!(0)
    rescue Exception # rubocop:disable Lint/RescueException
      exit!(1)
    end
    raise Error, "soundtrack synthesis failed" unless Process.wait2(pid).last.success?
  end

  def ffmpeg(dir, *args)
    # Lowest CPU priority, so the web server still answers health checks on a 0.1 CPU plan.
    command = [ *NICE, "ffmpeg", "-hide_banner", "-loglevel", "error", "-y", "-nostdin", *GLOBAL_THREADS, *args ]
    stdout, status = Open3.capture2e(*command, chdir: dir)
    raise Error, "ffmpeg failed (#{status}): #{stdout.lines.first(12).join}" unless status.success?
  end

  def segment_chains(segments, dir, at: nil)
    inputs = []
    chains = segments.each_with_index.map do |segment, i|
      source =
        if segment.shot
          inputs.push(*shot_input(segment, at))
          "[#{inputs.count('-i') - 1}:v]#{shot_filters(segment, at)}"
        else
          "color=c=0x060608:s=#{W}x#{H}:r=#{FPS}:d=#{at ? 0.25 : segment.duration},format=yuv420p,#{timeline(at)}"
        end
      texts = segment.texts.flat_map { text_filters(it, segment, dir, "#{i}") }
      # ffmpeg 7 (the Docker image's) leaves setpts output without a frame rate, and xfade needs one.
      [ source, *texts, ("fps=#{FPS}" unless at), "setsar=1,format=yuv420p" ].compact.join(",") + "[s#{i}]"
    end
    [ inputs, chains ]
  end

  def shot_input(segment, at)
    shot = segment.shot
    if at
      last_frame = TrailerRecipe.clips.find { it["file"] == shot.clip }.to_h.fetch("duration", 4.0).to_f - 0.15
      [ *THREADS, "-ss", [ shot.start + at * shot.speed, last_frame ].min.round(3).to_s, "-t", "0.5", "-i", CLIPS.join(shot.clip).to_s ]
    else
      [ *THREADS, "-ss", shot.start.to_s, "-t", (segment.duration * shot.speed + 0.3).round(3).to_s, "-i", CLIPS.join(shot.clip).to_s ]
    end
  end

  def timeline(at)
    at ? "setpts=PTS-STARTPTS+#{at}/TB" : "setpts=PTS-STARTPTS"
  end

  def shot_filters(segment, at = nil)
    shot = segment.shot
    frames = (segment.duration * FPS).ceil
    zoom = "#{shot.zoom_from}+(#{shot.zoom_to}-#{shot.zoom_from})*(on+#{at ? (at * FPS).round : 0})/#{frames}"
    [
      "setpts=(PTS-STARTPTS)/#{shot.speed}", "fps=#{FPS}",
      # zoompan needs headroom above the output size to move smoothly; 640x360 clips already have it below 640.
      ("scale=#{W * 3 / 2}:#{H * 3 / 2}:force_original_aspect_ratio=increase,crop=#{W * 3 / 2}:#{H * 3 / 2}" if W >= 640),
      ("hflip" if shot.hflip),
      "zoompan=z='#{zoom}':x='iw/2-iw/zoom/2':y='ih/2-ih/zoom/2':d=1:s=#{W}x#{H}:fps=#{FPS}",
      "tpad=stop_mode=clone:stop_duration=3", "trim=duration=#{at ? 0.25 : segment.duration}", timeline(at),
      @recipe.grade,
      ("eq=brightness=-0.13:saturation=0.8" if segment.kind == :title),
      ("eq=brightness=-0.06" if segment.kind == :shot && segment.texts.any?)
    ].compact.join(",")
  end

  def joined(count)
    return "[s0]null[joined]" if count == 1

    starts = @recipe.segment_starts
    (1...count).map do |i|
      transition = @recipe.segments[i].transition
      from = i == 1 ? "[s0]" : "[x#{i - 1}]"
      to = i == count - 1 ? "[joined]" : "[x#{i}]"
      "#{from}[s#{i}]xfade=transition=#{transition[:name]}:duration=#{transition[:duration]}:offset=#{starts[i].round(3)}#{to}"
    end.join(";")
  end

  def post(duration, fades: true)
    look = @recipe.look
    bar = ((H - W / 2.39) / 2).round
    [
      ("vignette=angle=#{look[:vignette]}" if look[:vignette]),
      ("noise=alls=#{look[:grain]}:allf=t" if look[:grain].to_i.positive?),
      ("drawbox=x=0:y=0:w=iw:h=#{bar}:color=black:t=fill,drawbox=x=0:y=ih-#{bar}:w=iw:h=#{bar}:color=black:t=fill" if look[:letterbox]),
      ("fade=t=in:st=0:d=0.3,fade=t=out:st=#{(duration - 0.7).round(3)}:d=0.7" if fades),
      "format=yuv420p"
    ].compact.join(",")
  end

  def text_filters(text, segment, dir, key)
    role = text.role.to_sym
    font = %i[label tagline coming].include?(role) ? SMALL_FONT : text.font
    size, lines = fit(text.text, font, (text.size * K).round)
    lines.each_with_index.flat_map do |line, n|
      file = "t#{key}_#{role}_#{n}.txt"
      File.write(File.join(dir, file), line)
      center = H * LAYOUT.fetch(role) + (n - (lines.size - 1) / 2.0) * size * 1.2
      opts = base(file, font, size, role, center).merge(line:, dir:)
      animate(text.animation, role, segment.duration, opts)
    end
  end

  def fit(content, font, size)
    width = ->(s, fs) { s.length * fs * GLYPH_WIDTH.fetch(font) }
    lines = content.split("\n")
    lines = split_in_two(content) if lines.size == 1 && width.(content, size) > MAX_TEXT_WIDTH
    longest = lines.max_by(&:length)
    size = (size * MAX_TEXT_WIDTH / width.(longest, size)).floor if width.(longest, size) > MAX_TEXT_WIDTH
    [ [ size, px(10) ].max, lines ]
  end

  def split_in_two(content)
    words = content.split
    return [ content ] if words.size < 2

    cut = (1...words.size).min_by { (words[0...it].join(" ").length - words[it..].join(" ").length).abs }
    [ words[0...cut].join(" "), words[cut..].join(" ") ]
  end

  def base(file, font, size, role, center)
    color = role == :title ? @recipe.look[:title_color] : (role == :label ? "0xD9C9A8" : "0xF4F1EA")
    {
      textfile: file, fontfile: FONTS.join(font).to_s, size:, color:,
      x: "(w-text_w)/2", y: "#{center.round(1)}-text_h/2",
      shadow: "shadowcolor=black@0.6:shadowx=#{px(2)}:shadowy=#{px(2)}", delay: DELAY.fetch(role, 0.0)
    }
  end

  def animate(animation, role, duration, opts)
    s = opts[:delay]
    p = ->(len) { "clip((t-#{s})/#{len},0,1)" }
    out = role.in?(%i[title tagline coming]) ? "1" : "clip((#{duration}-t)/0.3,0,1)"
    alpha = ->(len) { "min(#{p.(len)},#{out})" }

    case role.in?(%i[title name presents teaser overlay credit]) ? animation : "fade_up"
    when "slow_fade" then [ drawtext(opts, alpha: alpha.(1.4)) ]
    when "slide_left" then [ drawtext(opts, alpha: alpha.(0.5), x: "(w-text_w)/2+#{px(70)}*pow(1-#{p.(0.7)},2)") ]
    when "drop_in" then [ drawtext(opts, alpha: alpha.(0.2), y: "#{opts[:y]}-#{px(50)}*pow(1-#{p.(0.35)},2)") ]
    # Not a fontsize animation: a per-frame fontsize expression crashes drawtext in ffmpeg 8.0.
    when "converge"
      ghost = "0.45*(1-#{p.(1.0)})*gt(t,#{s})"
      [ drawtext(opts, alpha: ghost, x: "(w-text_w)/2-#{px(60)}*(1-#{p.(1.0)})"),
        drawtext(opts, alpha: ghost, x: "(w-text_w)/2+#{px(60)}*(1-#{p.(1.0)})"),
        drawtext(opts, alpha: alpha.(1.0)) ]
    when "flicker"
      [ drawtext(opts, alpha: "if(lt(t,#{s}),0,if(lt(t,#{s}+0.9),gte(sin(43*t)+sin(17*t+1),0.3),#{out}))") ]
    when "glitch"
      jitter = "lt(t,#{s}+0.8)*(#{px(5)}*sin(97*t)+#{px(3)}*sin(41*t))"
      [ drawtext(opts, alpha: "0.7*lt(t,#{s}+0.8)", color: "0xFF2A4F", x: "(w-text_w)/2+#{jitter}"),
        drawtext(opts, alpha: "0.7*lt(t,#{s}+0.8)", color: "0x2AF4FF", x: "(w-text_w)/2-#{jitter}"),
        drawtext(opts, alpha: alpha.(0.3)) ]
    when "typewriter" then typewriter(opts, out)
    else [ drawtext(opts, alpha: alpha.(0.6), y: "#{opts[:y]}+#{px(18)}*(1-#{p.(0.6)})") ]
    end
  end

  # drawtext cannot reveal part of a string, so each prefix is its own filter shown in
  # its own time window, left-aligned at a fixed margin so the line does not jump.
  def typewriter(opts, out)
    chars = opts[:line].chars
    step = chars.size > 24 ? 2 : 1
    tick = 0.055 * step
    stops = (step..chars.size).step(step).to_a
    stops << chars.size unless stops.last == chars.size
    stops.each_with_index.map do |count, i|
      file = "#{opts[:textfile]}.#{count}"
      File.write(File.join(opts[:dir], file), chars.first(count).join)
      from = (opts[:delay] + i * tick).round(3)
      window = i == stops.size - 1 ? "gte(t,#{from})" : "between(t,#{from},#{(from + tick).round(3)})"
      drawtext(opts.merge(textfile: file), alpha: out, x: px(48).to_s, enable: window)
    end
  end

  def px(value)
    [ (value * K).round, 1 ].max
  end

  def drawtext(opts, alpha:, x: opts[:x], y: opts[:y], color: opts[:color], enable: nil)
    "drawtext=fontfile=#{opts[:fontfile]}:textfile=#{opts[:textfile]}:expansion=none:" \
      "fontsize=#{opts[:size]}:fontcolor=#{color}:alpha='#{alpha}':x='#{x}':y='#{y}':#{opts[:shadow]}" +
      (enable ? ":enable='#{enable}'" : "")
  end
end
