class ShowcaseController < ApplicationController
  def index
    @params = ShowcaseParams.parse(params)
    @movies = Catalog.new(@params).movies
  end
end
