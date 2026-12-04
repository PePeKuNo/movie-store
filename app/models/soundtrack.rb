# Synthesizes the trailer score from the recipe: a chord progression, bass, a mood-specific
# rhythm layer, impacts on every cut, a riser into the title and a closing hit.
# Pure Ruby on wavetables, so output is bit-identical for the same recipe.
class Soundtrack
  RATE = 22_050
  TABLE_SIZE = 4096
  SCALES = {
    "minor" => [ 0, 2, 3, 5, 7, 8, 10 ],
    "major" => [ 0, 2, 4, 5, 7, 9, 11 ],
    "dorian" => [ 0, 2, 3, 5, 7, 9, 10 ],
    "phrygian" => [ 0, 1, 3, 5, 7, 8, 10 ]
  }.freeze

  TABLES = {
    sine: Array.new(TABLE_SIZE) { Math.sin(2 * Math::PI * it / TABLE_SIZE) },
    saw: Array.new(TABLE_SIZE) { |i| (1..12).sum { |h| Math.sin(2 * Math::PI * h * i / TABLE_SIZE) / h } * 0.55 },
    square: Array.new(TABLE_SIZE) { |i| (1..11).step(2).sum { |h| Math.sin(2 * Math::PI * h * i / TABLE_SIZE) / h } * 0.9 }
  }.freeze

  def initialize(recipe)
    @recipe = recipe
    @music = recipe.music
    @rng = Random.new(@music[:seed])
    @length = (recipe.duration * RATE).ceil
    @buffer = Array.new(@length, 0.0)
    @scale = SCALES.fetch(@music[:scale])
    @beat = 60.0 / @music[:bpm]
  end

  def write(path)
    samples = render
    format = WaveFile::Format.new(:mono, :pcm_16, RATE)
    WaveFile::Writer.new(path.to_s, format) do |writer|
      writer.write(WaveFile::Buffer.new(samples, format))
    end
  end

  def render
    starts = @recipe.segment_starts
    title_at = starts.last
    chords(title_at)
    rhythm(title_at)
    starts.drop(1).each { impact(it, light: playful?) }
    riser(title_at - 1.3, title_at)
    finale(title_at)
    master
  end

  private

  def playful? = %w[playful tender].include?(@music[:mood])

  def note(degree, octave = 0)
    steps, index = degree.divmod(@scale.size)
    @music[:root] + 12 * (octave + steps) + @scale[index]
  end

  def freq(midi) = 440.0 * 2**((midi - 69) / 12.0)

  def osc(table, midi_or_hz, from, length, amp, attack: 0.01, release: 0.1, decay: nil, detune: 0.0, hz: false)
    wave = TABLES.fetch(table)
    f = (hz ? midi_or_hz : freq(midi_or_hz)) * (1 + detune)
    first = (from * RATE).floor
    count = (length * RATE).floor
    step = f * TABLE_SIZE / RATE
    phase = @rng.rand(TABLE_SIZE).to_f
    count.times do |i|
      pos = first + i
      break if pos >= @length
      next if pos.negative?

      t = i.fdiv(RATE)
      env = [ t / attack, 1.0, (length - t) / release ].min
      env *= Math.exp(-t * decay) if decay
      @buffer[pos] += wave[phase.to_i % TABLE_SIZE] * amp * env
      phase += step
    end
  end

  # One-pole low-pass over a section, used to darken pads and tame noise.
  def smooth(samples, cutoff)
    a = Math.exp(-2 * Math::PI * cutoff / RATE)
    y = 0.0
    samples.map { y = (1 - a) * it + a * y }
  end

  def chords(until_at)
    progression = @music[:progression]
    span = until_at / progression.size
    progression.each_with_index do |degree, i|
      at = i * span
      [ 0, 2, 4 ].each do |third|
        [ -0.0025, 0.0025 ].each do |detune|
          osc(:saw, note(degree + third, 1), at, span + 0.3, pad_level, attack: 0.35, release: 0.4, detune:)
        end
      end
      osc(:sine, note(degree, -1), at, span + 0.2, 0.22, attack: 0.05, release: 0.3)
    end
    soften(0, until_at + 0.3, playful? ? 2400 : 1300)
  end

  def pad_level = @music[:mood] == "dread" ? 0.025 : 0.035

  def soften(from, to, cutoff)
    first = (from * RATE).floor.clamp(0, @length)
    last = (to * RATE).floor.clamp(0, @length)
    @buffer[first...last] = smooth(@buffer[first...last], cutoff)
  end

  def rhythm(until_at)
    case @music[:mood]
    when "epic" then each_beat(until_at, 1) { |t, n| drum(t, n.even? ? 1.0 : 0.6) }
    when "pulse" then each_beat(until_at, 0.5) { |t, n| pluck(note([ 0, 0, 4, 0, 7, 0, 4, 2 ][n % 8], 1), t, :square, 0.05) }
    when "tense" then each_beat(until_at, 0.5) { |t, n| pluck(note(n % 4 == 3 ? 1 : 0, 0), t, :saw, 0.06) }
    when "dread" then each_beat(until_at, 2) { |t, _| heartbeat(t) }
    else melody(until_at)
    end
  end

  def each_beat(until_at, beats)
    t = 0.0
    n = 0
    while t < until_at
      yield t, n
      t += @beat * beats
      n += 1
    end
  end

  def pluck(midi, at, table, amp)
    osc(table, midi, at, 0.25, amp, attack: 0.003, release: 0.05, decay: 14)
  end

  def melody(until_at)
    degree = 4
    step = @music[:mood] == "tender" ? 2 : 1
    each_beat(until_at, step) do |t, n|
      degree = (degree + [ -2, -1, 1, 2, 0 ][@rng.rand(5)]).clamp(0, 9)
      osc(:sine, note(degree, 2), t, @beat * step, 0.09, attack: 0.005, release: 0.2, decay: 3)
      osc(:sine, note(degree, 3), t, @beat * step, 0.025, attack: 0.005, release: 0.1, decay: 6)
      drum(t, 0.45) if @music[:mood] == "playful" && n.even?
    end
  end

  def drum(at, level)
    sweep(at, 0.4, 130, 48, 0.55 * level, decay: 8)
    noise(at, 0.12, 0.12 * level, decay: 30, cutoff: 1800)
  end

  def heartbeat(at)
    [ 0.0, 0.22 ].each { |offset| thump(at + offset, 55, 0.45) }
  end

  def thump(at, hz, amp)
    sweep(at, 0.5, hz * 1.8, hz, amp, decay: 7)
  end

  def impact(at, light:)
    if light
      thump(at, 70, 0.35)
    else
      sweep(at, 1.4, 90, 34, 0.75, decay: 2.6)
      noise(at, 0.5, 0.35, decay: 9, cutoff: 2500)
    end
  end

  def riser(from, to)
    return if from.negative? || playful?

    length = to - from
    noise(from, length, 0.18, cutoff: 4000, ramp: true)
    sweep(from, length, 180, 900, 0.08, ramp: true)
  end

  def finale(at)
    if playful?
      [ 0, 2, 4, 7 ].each { |d| osc(:sine, note(d, 2), at + d * 0.03, 2.5, 0.08, attack: 0.005, release: 0.6, decay: 1.5) }
      thump(at, 65, 0.4)
    else
      impact(at, light: false)
      [ [ note(0, -1), 0.22 ], [ note(4, -1), 0.14 ], [ note(0, -2), 0.2 ] ].each do |midi, amp|
        [ -0.004, 0.004 ].each { osc(:saw, midi, at, 2.4, amp, attack: 0.04, release: 1.0, decay: 0.9, detune: it) }
      end
      saturate(at, at + 2.4)
    end
  end

  def sweep(at, length, from_hz, to_hz, amp, decay: nil, ramp: false)
    first = (at * RATE).floor
    phase = 0.0
    (length * RATE).floor.times do |i|
      pos = first + i
      break if pos >= @length
      next if pos.negative?

      progress = i.fdiv(length * RATE)
      hz = from_hz * (to_hz / from_hz)**progress
      phase += 2 * Math::PI * hz / RATE
      env = ramp ? progress**2 : Math.exp(-i.fdiv(RATE) * decay)
      @buffer[pos] += Math.sin(phase) * amp * env
    end
  end

  def noise(at, length, amp, decay: nil, cutoff: 3000, ramp: false)
    first = (at * RATE).floor
    count = (length * RATE).floor
    raw = Array.new(count) { @rng.rand * 2 - 1 }
    smooth(raw, cutoff).each_with_index do |value, i|
      pos = first + i
      break if pos >= @length
      next if pos.negative?

      env = ramp ? (i.fdiv(count))**2 : Math.exp(-i.fdiv(RATE) * decay)
      @buffer[pos] += value * amp * env
    end
  end

  def saturate(from, to)
    ((from * RATE).floor...[ (to * RATE).floor, @length ].min).each { @buffer[it] = Math.tanh(@buffer[it] * 1.6) / 1.2 }
  end

  def master
    peak = @buffer.map(&:abs).max.to_f
    gain = peak.zero? ? 0.0 : 0.89 / peak
    fade_out = (0.8 * RATE).to_i
    @buffer.each_with_index.map do |value, i|
      tail = [ (@length - i).fdiv(fade_out), 1.0 ].min
      head = [ i.fdiv(0.03 * RATE), 1.0 ].min
      (value * gain * tail * head * 32_767).round.clamp(-32_768, 32_767)
    end
  end
end
