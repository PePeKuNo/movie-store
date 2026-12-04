Region = Data.define(:code, :label) do
  def self.all
    @all ||= YAML.load_file(Rails.root.join("config/regions.yml")).map { new(**it.transform_keys(&:to_sym)) }.freeze
  end

  def self.find(code)
    all.find { it.code == code } || all.first
  end
end
