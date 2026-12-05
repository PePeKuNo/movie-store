require "test_helper"

class ShowcaseControllerTest < ActionDispatch::IntegrationTest
  test "first page renders immediately with 20 movies" do
    get root_path
    assert_response :success
    assert_select "tbody.movie", 20
    assert_select "form.toolbar select#region"
  end

  test "same parameters render identical html" do
    2.times.map { get(root_path(seed: 99, page: 4)) && response.body.scan(/<tbody.*?<\/tbody>/m) }.then { assert_equal(*it) }
  end

  test "gallery batch frame contains the next lazy batch" do
    get root_path(view: "gallery", page: 3), headers: { "Turbo-Frame" => "batch-3" }
    assert_select "turbo-frame#batch-3 article.card", 20
    assert_select "turbo-frame#batch-4[loading=lazy]"
  end

  test "trailer endpoint answers 503 when it cannot render" do
    recipe = TrailerRecipe.for(Catalog.movie(ShowcaseParams.parse(region: "en-US", seed: "1"), 1))
    FileUtils.rm_f(Dir[TrailerRenderer::CACHE.join("#{recipe.digest}*")])
    TrailerRenderer.instance_variable_set(:@available, false)
    get trailer_path(region: "en-US", seed: 1, index: 1, format: :mp4)
    assert_response :service_unavailable
  ensure
    TrailerRenderer.instance_variable_set(:@available, nil)
  end

  test "export streams a zip of the page's trailers named after the movies" do
    skip "needs ffmpeg and the clip pack" unless TrailerRenderer.ready?
    get export_path(region: "uk", seed: 8, page: 2)
    assert_response :success
    assert_equal "application/zip", response.media_type
    zip = Rails.root.join("tmp/export-test.zip").tap { it.binwrite(response.body) }
    names, = Open3.capture2("zipinfo", "-1", zip.to_s)
    titles = Catalog.new(ShowcaseParams.parse(region: "uk", seed: "8", page: "2")).movies.map(&:title)
    assert_equal 20, names.lines.size
    assert_equal titles.first.delete("/\\:*?\"<>|"), names.lines.first.chomp.delete_suffix(".mp4")
  ensure
    zip&.delete if zip&.exist?
  end
end
