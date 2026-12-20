# frozen_string_literal: true

# Homebrew DSL stub for the formula coverage harness.
#
# Formulas are Ruby programs written against a large DSL (`desc`, `url`,
# `resource`, `virtualenv_create`, `test do`, ...). Homebrew itself is not
# loadable outside a real brew installation, so this file defines just
# enough of the DSL - as RECORDING stubs - for the specs to `load` every
# file under Formula/ and execute every line of it.
#
# What that buys us: execution coverage of the Ruby, including every
# platform branch. Ruby's coverage counters do not accumulate across
# re-loads of the same file, so the harness is built around a stronger
# invariant instead: EVERY load of a formula executes every executable
# line. Concretely:
#
#   * on_macos/on_linux blocks are platform-gated in real Homebrew; the
#     stub runs them unconditionally, cycling the fake cpu through
#     [:arm, :intel] each time, so all four os/cpu branch combinations
#     execute (x-ray.rb doesn't branch on platform today, but the next
#     formula added to this tap might).
#   * `resource "name" do ... end` blocks instance_eval their bodies
#     against a recording Resource stub, so every url/sha256 line inside
#     them executes too (x-ray.rb carries nine of these).
#   * The Python venv helpers (Language::Python::Virtualenv) return
#     recording stubs that never shell out to pip or python.
#
# What this does not buy us: behavior. Stubbed helpers return canned
# values and the Minitest-style asserts are vacuous recorders, so a test
# block passing here proves nothing about the real tool. `brew test` in
# brew-formula-test.yml remains the source of truth for real installs.
#
# The stub mirrors Homebrew's own top-level namespace (Formula,
# Hardware, Language::Python). This process never loads real Homebrew,
# and nothing else shares the namespace.

module HomebrewStub
  # Fake path object backing bin, libexec, testpath, and friends.
  # Nothing ever touches the filesystem; writes are recorded instead.
  class FakePath
    def initialize(path = "/opt/homebrew")
      @path = path.to_s
    end

    # bin/"x-ray", (pkgshare/"bin").mkpath, ...
    def /(other)
      self.class.new("#{@path}/#{other}")
    end

    # bin.install "bin/comify" / venv.pip_install buildpath
    def install(*sources)
      HomebrewStub.install_log << [@path, sources]
      self
    end

    def mkpath
      self
    end

    def write(content = nil)
      HomebrewStub.file_writes << [@path, content]
      self
    end

    # (bin/"x-ray").write_env_script libexec/"bin/xray", PATH: ..., ...
    def write_env_script(target, env = {})
      HomebrewStub.env_scripts << [@path, target.to_s, env]
      self
    end

    def exist?
      true
    end

    def executable?
      true
    end

    def to_s
      @path
    end

    def to_str
      @path
    end

    def inspect
      "#<#{self.class.name} #{@path}>"
    end
  end

  # One `resource "name" do ... end` stanza. The block is instance_eval'd
  # against this recording stub, so the url/sha256 lines inside the block
  # count as executed instead of being swallowed whole.
  class Resource
    attr_reader :name

    def initialize(name)
      @name = name
    end

    # Recorded DSL calls, same shape as Formula.dsl_calls.
    def dsl_calls
      @dsl_calls ||= Hash.new { |h, k| h[k] = [] }
    end

    def method_missing(dsl, *args, **kwargs, &block)
      dsl_calls[dsl] << [args, kwargs]
      nil
    end

    def respond_to_missing?(_name, _include_private = false)
      true
    end
  end

  # What virtualenv_create hands back; pip_install records its targets
  # and never runs pip.
  class Virtualenv
    attr_reader :python, :pip_installs

    def initialize(python)
      @python = python
      @pip_installs = []
    end

    # venv.pip_install resources / venv.pip_install buildpath
    def pip_install(*targets)
      @pip_installs << targets
      self
    end
  end

  # Base class every Formula/*.rb inherits from.
  class Formula
    class << self
      # Recorded class-level DSL calls: desc, homepage, url, sha256,
      # license, depends_on, ... - each entry is [args, kwargs].
      def dsl_calls
        @dsl_calls ||= Hash.new { |h, k| h[k] = [] }
      end

      # See the file header: blocks run unconditionally under both
      # arches so every platform branch executes on every load.
      def on_macos(&block)
        HomebrewStub.with_arch(%i[arm intel], &block)
      end

      def on_linux(&block)
        HomebrewStub.with_arch(%i[arm intel], &block)
      end

      # `resource "name" do ... end` - records the resource AND executes
      # its body against the recording Resource stub (see file header).
      def resource(name, &block)
        res = Resource.new(name)
        res.instance_eval(&block) if block
        resources << res
        res
      end

      def resources
        @resources ||= []
      end

      # `test do ... end` stores its block for the spec to instance_exec.
      def test(&block)
        @test_block = block
      end

      def test_block
        @test_block
      end

      # Anything unrecognized at the class level is Homebrew DSL: record
      # it and move on. That is deliberately permissive - the point is
      # exercising lines, not validating the DSL (brew audit does that).
      def method_missing(dsl, *args, **kwargs, &block)
        dsl_calls[dsl] << [args, kwargs]
        nil
      end

      def respond_to_missing?(_name, _include_private = false)
        true
      end
    end

    # Path helpers available inside install and test blocks.
    def bin
      @bin ||= FakePath.new("/opt/homebrew/bin")
    end

    def libexec
      @libexec ||= FakePath.new("/opt/homebrew/libexec")
    end

    def pkgshare
      @pkgshare ||= FakePath.new("/opt/homebrew/opt/stub/share")
    end

    def share
      @share ||= FakePath.new("/opt/homebrew/share")
    end

    def prefix
      @prefix ||= FakePath.new("/opt/homebrew")
    end

    def man1
      @man1 ||= FakePath.new("/opt/homebrew/share/man/man1")
    end

    def buildpath
      @buildpath ||= FakePath.new("/tmp/stub-buildpath")
    end

    def testpath
      @testpath ||= FakePath.new("/tmp/stub-testpath")
    end

    # Real Homebrew's Formula#caveats returns nil unless a formula overrides
    # it. The same default here lets run_formula call it on every load, so a
    # formula's `def caveats` body always executes.
    def caveats
      nil
    end

    # Homebrew helper: the opt/ prefix of another formula's install -
    # x-ray.rb builds the pymupdf PYTHONPATH out of these.
    def formula_opt_prefix(name)
      FakePath.new("/opt/homebrew/opt/#{name}")
    end

    # The class-level `resource` stanzas, for `venv.pip_install
    # resources` inside install blocks.
    def resources
      self.class.resources
    end

    # Kernel#system is shadowed on purpose: install/test blocks must never
    # exec anything real, they only record.
    def system(*args)
      HomebrewStub.system_log << args
      true
    end

    def chmod(_mode, *paths)
      HomebrewStub.chmod_log << paths
      true
    end

    def std_go_args(**_kwargs)
      ["-s", "-w"]
    end

    def std_cargo_args
      ["--root", "/tmp/stub-cargo-root"]
    end

    # shell_output records the command (unlike the other canned helpers)
    # because x-ray.rb's end-to-end wrapper invocation only exists as a
    # shell_output argument - recording is the only way the spec can see
    # that the test block actually exercised the wrapper.
    def shell_output(command, _expected_exit_status = nil)
      HomebrewStub.system_log << ["shell_output", command]
      "stubbed shell output\n"
    end

    def pipe_output(_command, _stdin = nil, **_kwargs)
      "stubbed pipe output\n"
    end

    # Minitest-style assertions from Homebrew's test harness, vacuous by
    # design (see file header). They return nil like real asserts do.
    def assert_equal(*); end

    def assert_match(*); end

    def assert_path_exists(*); end

    def assert_predicate(*); end

    def assert_output(*); end
  end

  class << self
    attr_accessor :arch

    # Fake platform state, reset before every example.
    def reset!
      @arch = :arm
      @system_log = []
      @install_log = []
      @file_writes = []
      @chmod_log = []
      @env_scripts = []
      @venv_creations = []
    end

    # Run the block once per arch in arches, restoring the previous arch -
    # via ensure, so a raising block cannot leak a fake arch into later
    # examples. This is what lets a single load of a platform-branching
    # formula execute all four of its url/sha256 branches.
    def with_arch(arches)
      previous = @arch
      arches.each do |arch|
        @arch = arch
        begin
          yield
        ensure
          @arch = previous
        end
      end
    end

    def system_log
      @system_log ||= []
    end

    def install_log
      @install_log ||= []
    end

    def file_writes
      @file_writes ||= []
    end

    def chmod_log
      @chmod_log ||= []
    end

    # (bin/"x-ray").write_env_script target, env
    def env_scripts
      @env_scripts ||= []
    end

    # One entry per virtualenv_create call.
    def venv_creations
      @venv_creations ||= []
    end
  end
  reset!
end

# Homebrew's Hardware::CPU, driven by the fake arch instead of the host.
module Hardware
  module CPU
    class << self
      def arm?
        HomebrewStub.arch == :arm
      end

      def intel?
        HomebrewStub.arch == :intel
      end
    end
  end
end

# Real Homebrew is a top-level constant; so is the stub.
Formula = HomebrewStub::Formula

# Language::Python - what x-ray.rb mixes in (Virtualenv, for
# virtualenv_create) and calls (site_packages, to build the pymupdf
# PYTHONPATH out of formula opt prefixes).
module Language
  module Python
    # Relative site-packages path for a given python inside Homebrew's
    # prefix - same shape real Homebrew returns, so FakePath#/ joins it
    # onto a formula opt prefix the way the formula does at runtime.
    def self.site_packages(python)
      "lib/#{python}/site-packages"
    end

    # Included via `include Language::Python::Virtualenv` in the formula
    # class body; provides the virtualenv_create that install blocks call.
    module Virtualenv
      # virtualenv_create(libexec, "python3.15") - returns the recording
      # Virtualenv stub; never runs python or pip.
      def virtualenv_create(_path, python, *_args, **_kwargs)
        venv = HomebrewStub::Virtualenv.new(python)
        HomebrewStub.venv_creations << venv
        venv
      end
    end
  end
end
