# frozen_string_literal: true

# formula_spec.rb - loads every Formula/*.rb against the Homebrew DSL
# stub and executes install, caveats and the test block. Combined with the
# stub's platform-branch cycling and resource-body execution, every load
# executes every executable line, which keeps Ruby's per-load coverage
# counters from dropping lines no matter which example runs last.

# Local variable (not a constant: constants assigned inside a describe
# block land on top-level Object and warn on re-definition).
formula_dir = File.expand_path("../Formula", __dir__)

RSpec.describe "formula coverage harness" do
  # Homebrew file-name -> class-name mapping: x-ray.rb -> XRay,
  # a-future-tool.rb -> AFutureTool
  def classify(path)
    File.basename(path, ".rb").split("-").map(&:capitalize).join
  end

  # Reset the stub, remove any class a previous example left behind, and
  # load the formula fresh so SimpleCov instruments this load.
  def load_formula(path)
    HomebrewStub.reset!
    klass_name = classify(path)
    Object.send(:remove_const, klass_name) if Object.const_defined?(klass_name, false)
    load path
    Object.const_get(klass_name)
  end

  def run_formula(klass)
    formula = klass.new
    formula.install
    formula.caveats
    formula.instance_exec(&klass.test_block) if klass.test_block
    formula
  end

  Dir[File.join(formula_dir, "*.rb")].sort.each do |path|
    describe File.basename(path) do
      it "executes every line, all platform branches included" do
        klass = load_formula(path)
        formula = run_formula(klass)

        # Every formula must carry the metadata brew audit demands.
        expect(klass.test_block).to be_a(Proc)

        dsl = klass.dsl_calls
        expect(dsl[:desc].length).to eq(1)
        expect(dsl[:desc].first.first.first).to be_a(String)
        expect(dsl[:homepage].length).to eq(1)
        expect(dsl[:homepage].first.first.first).to start_with("https://")
        expect(dsl[:url]).not_to be_empty
        expect(dsl[:license].length).to eq(1)

        # A sha256 typo fails here long before brew audit gets a chance -
        # for the source tarball and for every pip resource stanza.
        dsl[:sha256].each do |args, _kwargs|
          expect(args.first).to match(/\A[0-9a-f]{64}\z/)
        end
        klass.resources.each do |resource|
          expect(resource.dsl_calls[:url]).not_to be_empty
          resource.dsl_calls[:sha256].each do |args, _kwargs|
            expect(args.first).to match(/\A[0-9a-f]{64}\z/)
          end
        end

        # sanity: the formula object executed without raising
        expect(formula).to be_an_instance_of(klass)
      end
    end
  end

  # x-ray.rb's python linkage: the venv must be built with the same
  # python@X.Y the formula declares as a dependency, and the wrapper's
  # PYTHONPATH must point at the pymupdf/mupdf site-packages built for
  # that same python. Issue #60 happened when the venv's python silently
  # diverged from the one homebrew-core builds pymupdf against, so every
  # linkage point is asserted against the single declared version. The
  # assertions are structural (not version-pinned), so a routine python
  # migration bumps one line and stays green - but leaving any other
  # linkage point behind fails here instead of failing on install.
  describe "x-ray.rb python linkage" do
    it "builds the venv and wrapper PYTHONPATH from the declared python@X.Y" do
      klass = load_formula(File.join(formula_dir, "x-ray.rb"))
      run_formula(klass)

      # exactly one python@X.Y dependency, whose version drives the rest
      python_deps = klass.dsl_calls[:depends_on].map { |args, _kwargs| args.first }
        .grep(/\Apython@\d+(\.\d+)?\z/)
      expect(python_deps.size).to eq(1)
      version = python_deps.first.split("@").last # e.g. "3.15"

      # the brew formulas providing the fitz bindings the wrapper needs
      expect(klass.dsl_calls[:depends_on].map { |args, _kwargs| args.first })
        .to include("mupdf", "pymupdf")

      # one venv, created with "python#{version}"
      expect(HomebrewStub.venv_creations.length).to eq(1)
      venv = HomebrewStub.venv_creations.first
      expect(venv.python).to eq("python#{version}")

      # pip installs: all resource stanzas in one call, then the source tree
      expect(venv.pip_installs.length).to eq(2)
      expect(venv.pip_installs.first.first).to eq(klass.resources)
      expect(venv.pip_installs.last.first).to be_a(HomebrewStub::FakePath) # buildpath

      # PyMuPDF is excluded from the pip resources on purpose (the brew
      # `pymupdf` formula provides the fitz bindings) - a regression
      # here would double-install it and break that linkage.
      expect(klass.resources.map(&:name)).not_to include(match(/pymupdf/i))

      # the wrapper: bin/x-ray, an env script over the venv's bin/xray
      expect(HomebrewStub.env_scripts.length).to eq(1)
      script_path, target, env = HomebrewStub.env_scripts.first
      expect(script_path.to_s).to end_with("/bin/x-ray")
      expect(target).to end_with("/libexec/bin/xray")
      expect(env).to include(:PATH, :PYTHONPATH)

      # PYTHONPATH points at the mupdf/pymupdf site-packages built for
      # the SAME python as the venv - the issue #60 linkage
      expect(env[:PYTHONPATH]).to include("/opt/mupdf/lib/python#{version}/site-packages")
      expect(env[:PYTHONPATH]).to include("/opt/pymupdf/lib/python#{version}/site-packages")
    end

    it "exercises the fitz import and the end-to-end wrapper in the test block" do
      klass = load_formula(File.join(formula_dir, "x-ray.rb"))
      run_formula(klass)

      # the test block imports xray+fitz through the venv python... (the
      # interpreter argument is recorded as a FakePath - what the formula
      # actually passed - so it's read via to_s)
      imports = HomebrewStub.system_log.select { |entry| entry.include?("-c") }
      expect(imports.length).to eq(1)
      expect(imports.first.first.to_s).to end_with("/libexec/bin/python")
      expect(imports.first.last).to eq("import xray; from fitz import Document")

      # ...then runs the bin/x-ray wrapper end-to-end on a test PDF
      expect(HomebrewStub.system_log).to include(
        a_collection_including("shell_output", a_string_matching(%r{bin/x-ray .*test\.pdf}))
      )

      # the test PDF itself was written under testpath
      expect(HomebrewStub.file_writes.map(&:first)).to include(a_string_ending_with("/test.pdf"))
    end
  end

  # x-ray.rb's command name: the tap ships `x-ray` although upstream's
  # console script is `xray`, because homebrew-core's `xray` formula is
  # the Xray-core proxy and owns bin/xray (settled with upstream in
  # freelawproject/x-ray#188). The caveats are the only place a
  # `brew install` user learns that, so they have to keep saying it.
  describe "x-ray.rb command name" do
    it "explains in caveats why the command is x-ray rather than xray" do
      klass = load_formula(File.join(formula_dir, "x-ray.rb"))
      text = run_formula(klass).caveats

      expect(text).to include("`x-ray`", "`xray`")
    end
  end
end
