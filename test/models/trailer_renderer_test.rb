require "test_helper"

class TrailerRendererTest < ActiveSupport::TestCase
  setup do
    skip "needs ffmpeg and the clip pack" unless TrailerRenderer.available? && TrailerRecipe.clips.any?
    @movie = Catalog.movie(ShowcaseParams.parse(region: "uk", seed: "2024"), 7)
    @renderer = TrailerRenderer.new(TrailerRecipe.for(@movie))
  end

  def probe(path, entries)
    out, = Open3.capture2("ffprobe", "-v", "error", "-show_entries", entries, "-of", "csv=p=0", path.to_s)
    out.split
  end

  test "renders a 6-12 s H.264/AAC trailer, byte-identical on re-render" do
    path = @renderer.mp4_path
    first = Digest::SHA256.file(path).hexdigest
    assert_equal %w[h264 aac], probe(path, "stream=codec_name")
    assert_includes 6.0..12.0, probe(path, "format=duration").first.to_f

    path.delete
    assert_equal first, Digest::SHA256.file(TrailerRenderer.new(TrailerRecipe.for(@movie)).mp4_path).hexdigest
  end

  test "renders a poster frame" do
    path = @renderer.poster_path
    assert_equal [ "#{TrailerRenderer::W},#{TrailerRenderer::H}" ], probe(path, "stream=width,height")
  end

  test "a page request gets Busy instead of queueing when the render queue is full" do
    TrailerRenderer::QUEUE[:size] = TrailerRenderer::MAX_QUEUED
    fresh = TrailerRecipe.for(Catalog.movie(ShowcaseParams.parse(region: "en-US", seed: "31"), 5))
    FileUtils.rm_f(Dir[TrailerRenderer::CACHE.join("#{fresh.digest}*")])
    assert_raises(TrailerRenderer::Busy) { TrailerRenderer.new(fresh, patient: false).poster_path }
  ensure
    TrailerRenderer::QUEUE[:size] = 0
  end
end
