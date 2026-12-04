# Everything random about a trailer, decided up front from the movie's :trailer stream.
# The renderer and the soundtrack only execute it, so the same recipe always gives
# the same video, and the digest of the recipe is a safe cache key.
class TrailerRecipe
  FPS = 24

  # Base looks; each is further jittered per trailer (see #grade).
  GRADES = {
    "teal_orange" => "colorbalance=rs=-0.08:bs=0.12:rh=0.12:bh=-0.10,eq=contrast=1.15:saturation=1.2",
    "punchy" => "eq=contrast=1.3:saturation=1.35:gamma=0.95",
    "cold_steel" => "colorbalance=bs=0.15:bm=0.08:rh=-0.05,eq=saturation=0.7:contrast=1.2",
    "bleach" => "eq=saturation=0.35:contrast=1.35:brightness=-0.02",
    "golden" => "colorbalance=rs=0.10:gs=0.04:rm=0.12:gm=0.05:bm=-0.10,eq=saturation=1.15",
    "vivid" => "eq=saturation=1.5:contrast=1.1",
    "warm_film" => "curves=preset=vintage,eq=saturation=0.95",
    "pastel" => "eq=saturation=0.8:brightness=0.05:contrast=0.9,colorbalance=rh=0.05:bh=0.05",
    "noir" => "hue=s=0,eq=contrast=1.45:brightness=-0.03",
    "sodium" => "colorchannelmixer=rr=1.1:gg=0.85:bb=0.6,eq=contrast=1.2",
    "faded" => "curves=all='0/0.08 1/0.92',eq=saturation=0.7",
    "muted" => "eq=saturation=0.55:contrast=1.05",
    "mystic" => "colorbalance=bs=0.15:rm=0.08:bm=0.12,eq=saturation=1.1:contrast=1.1",
    "sickly" => "colorbalance=gs=0.12:gm=0.08:rh=-0.05,eq=saturation=0.55:contrast=1.3:brightness=-0.05",
    "desaturated_red" => "hue=s=0.25,colorchannelmixer=rr=1.15,eq=contrast=1.3",
    "neon_cyan" => "colorbalance=bs=0.2:gs=0.1:rh=0.1:bh=0.15,eq=saturation=1.4:contrast=1.15"
  }.freeze

  # Segment layouts. :card is text on black, :shot is a clip, :title is the closing title over a clip.
  STRUCTURES = [
    %i[presents shot teaser shot title],
    %i[shot_teaser shot_starring shot title],
    %i[teaser shot shot_starring director title],
    %i[presents shot_starring shot teaser title],
    %i[shot_teaser shot shot_starring title_card],
    %i[teaser shot_starring shot shot title]
  ].freeze

  Shot = Data.define(:clip, :start, :speed, :zoom_from, :zoom_to, :hflip)
  Text = Data.define(:role, :text, :font, :size, :animation)
  Segment = Data.define(:kind, :duration, :shot, :texts, :transition)

  attr_reader :segments, :grade, :look, :music, :movie_title

  def self.for(movie)
    new(movie, SeedStream.random(movie.seed, movie.region, movie.index, :trailer))
  end

  def self.styles
    @styles ||= YAML.load_file(Rails.root.join("config/trailer_styles.yml"), aliases: true).freeze
  end

  def self.clips
    @clips ||= begin
      path = Rails.root.join("config/clips.yml")
      path.exist? ? YAML.load_file(path).freeze : [].freeze
    end
  end

  def initialize(movie, rng)
    @movie = movie
    @rng = rng
    @style = self.class.styles.fetch(movie.genre_id)
    @font = pick(@style["fonts"])
    @movie_title = @rng.rand < 0.6 ? movie.title.upcase : movie.title
    @look = build_look
    @grade = @look[:filter]
    @segments = build_segments
    @music = build_music
  end

  def duration
    segments.sum(&:duration) - segments.drop(1).sum { it.transition[:duration] }
  end

  # Start time of each segment in the final (cross-faded) timeline.
  def segment_starts
    segments.each_with_index.each_with_object([]) do |(segment, i), starts|
      starts << (i.zero? ? 0.0 : starts.last + segments[i - 1].duration - segment.transition[:duration])
    end
  end

  def to_h
    { title: movie_title, look:, music:, segments: segments.map { deep_h(it) } }
  end

  def digest
    Digest::SHA256.hexdigest(JSON.generate(to_h))[0, 24]
  end

  private

  def faker(&)
    FakerScope.with(@movie.region, @rng, &)
  end

  def pick(list)
    list[@rng.rand(list.size)]
  end

  def between(range)
    (range.begin + @rng.rand * (range.end - range.begin)).round(3)
  end

  def build_look
    base = pick(@style["grades"])
    jitter = "eq=brightness=#{between(-0.04..0.03)}:saturation=#{between(0.85..1.15)}"
    {
      name: base,
      filter: "#{GRADES.fetch(base)},#{jitter}",
      vignette: @rng.rand < 0.7 ? between(0.35..0.75) : nil,
      grain: @rng.rand < 0.6 ? @rng.rand(2..6) : 0,
      letterbox: @rng.rand < 0.55,
      title_color: pick(@style.fetch("title_colors", %w[0xFFFFFF 0xF3E9D2 0xFFD27A 0xE6ECF2]))
    }
  end

  def build_segments
    clips = choose_clips(3)
    structure = pick(STRUCTURES)
    structure.each_with_index.map do |kind, i|
      transition = { name: pick(@style["transitions"]), duration: between(0.3..0.6) }
      build_segment(kind, clips, transition, last: i == structure.size - 1)
    end
  end

  # Genre tags are preferred, but any clip can appear so that hundreds of clips
  # combine into a practically unique set per movie.
  def choose_clips(count)
    pool = self.class.clips
    return [] if pool.empty?

    tagged = pool.select { (it["tags"] & @style["tags"]).any? }
    chosen = []
    while chosen.size < [ count, pool.size ].min
      source = tagged.size > chosen.size && @rng.rand < 0.85 ? tagged : pool
      candidate = pick(source)
      chosen << candidate unless chosen.include?(candidate)
    end
    chosen
  end

  def build_segment(kind, clips, transition, last:)
    case kind
    when :presents then card(faker { Faker::MovieStore.presents }, :presents, transition)
    when :teaser then card(teaser, :teaser, transition)
    when :director then card(director_credit, :credit, transition)
    when :shot then shot_segment(clips, [], transition)
    when :shot_teaser then shot_segment(clips, [ text(:overlay, teaser, 30) ], transition)
    when :shot_starring then shot_segment(clips, starring, transition)
    when :title then title_segment(clips, transition, over_shot: true)
    when :title_card then title_segment(clips, transition, over_shot: false)
    end.then { last ? it.with(duration: (it.duration + 0.6).round(3)) : it }
  end

  def card(content, role, transition)
    Segment.new(kind: :card, duration: between(1.4..1.9), shot: nil,
                texts: [ text(role, content, role == :teaser ? 34 : 26) ], transition:)
  end

  def shot_segment(clips, texts, transition)
    Segment.new(kind: :shot, duration: between(1.9..2.6), shot: next_shot(clips), texts:, transition:)
  end

  def title_segment(clips, transition, over_shot:)
    texts = [ text(:title, movie_title, title_size, pick(@style["title_animations"])),
              text(:tagline, @movie.tagline, 20), text(:coming, coming_line, 14) ]
    Segment.new(kind: over_shot ? :title : :title_card, duration: between(2.6..3.1),
                shot: over_shot ? next_shot(clips) : nil, texts:, transition:)
  end

  def next_shot(clips)
    @used ||= 0
    clip = clips[@used % [ clips.size, 1 ].max]
    @used += 1
    return nil unless clip

    zoom_in = @rng.rand < 0.65
    from, to = zoom_in ? [ 1.0, between(1.08..1.22) ] : [ between(1.1..1.22), 1.0 ]
    Shot.new(clip: clip["file"], start: between(0.0..[ clip["duration"].to_f - 3.2, 0.0 ].max),
             speed: pick([ 0.6, 0.75, 0.85, 1.0, 1.0, 1.15 ]), zoom_from: from, zoom_to: to,
             hflip: @rng.rand < 0.3)
  end

  def text(role, content, size, animation = pick(%w[fade_up slow_fade slide_left converge]))
    Text.new(role:, text: content, font: @font, size:, animation:)
  end

  def teaser
    @teaser ||= faker { Faker::MovieStore.teaser }
  end

  def starring
    actor = @movie.actors[@rng.rand(@movie.actors.size)]
    [ text(:label, faker { Faker::MovieStore.label(:starring) }, 14), text(:name, actor.upcase, 30) ]
  end

  def director_credit
    "#{faker { Faker::MovieStore.label(:directed_by) }}\n#{@movie.director.upcase}"
  end

  def coming_line
    "#{faker { Faker::MovieStore.label(:coming) }} · #{@movie.year}"
  end

  def title_size
    length = movie_title.length
    if length <= 14 then 54
    elsif length <= 24 then 44
    else 34
    end
  end

  def build_music
    bpm_range = @style.dig("music", "bpm")
    {
      mood: @style.dig("music", "mood"),
      scale: @style.dig("music", "scale"),
      root: @rng.rand(38..46),
      bpm: @rng.rand(bpm_range[0]..bpm_range[1]),
      progression: pick([ [ 0, 5, 3, 4 ], [ 0, 3, 5, 4 ], [ 0, 6, 5, 4 ], [ 0, 5, 6, 3 ], [ 0, 2, 5, 4 ] ]),
      seed: @rng.rand(2**31)
    }
  end

  def deep_h(value)
    case value
    when Data then value.to_h.transform_values { deep_h(it) }
    when Array then value.map { deep_h(it) }
    when Hash then value.transform_values { deep_h(it) }
    else value
    end
  end
end
