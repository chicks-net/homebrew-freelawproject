# typed: false
# frozen_string_literal: true

# Formula for x-ray - PDF redaction detection tool
class XRay < Formula
  include Language::Python::Virtualenv

  desc "Python library for finding bad redactions in PDF documents"
  homepage "https://github.com/freelawproject/x-ray"
  url "https://github.com/freelawproject/x-ray/archive/refs/tags/v1.0.0.tar.gz"
  sha256 "359e5ff1da4e35a5df02bfa19f0b78c24a9aacd79dcc8a04c32ad26675313645"
  license "BSD-2-Clause"

  depends_on "mupdf"
  depends_on "pymupdf"
  depends_on "python@3.15"

  # Metadata for `brew update-python-resources`, which regenerates the
  # resource blocks below by resolving this formula by NAME from the
  # tap (scripts/update-x-ray-resources.sh stages the tap copy; the
  # Renovate Resources workflow runs it on Renovate version-bump PRs).
  # pymupdf-lite (upstream's dependency since v1.0.0) and PyMuPDF are
  # excluded because the `pymupdf` formula dependency above provides the
  # same `pymupdf` module instead of a vendored pip resource (see the
  # pymupdf_python note below). python@3.15 is listed so
  # --install-dependencies can satisfy the resolver's pip.
  pypi_packages package_name:     "x-ray",
                exclude_packages: ["pymupdf-lite", "PyMuPDF"],
                dependencies:     ["python@3.15"]

  resource "anyio" do
    url "https://files.pythonhosted.org/packages/ce/19/fa55962e25ecd5e897310590262162001f34e4e3b2f411864d1da59e66e1/anyio-4.17.0.tar.gz"
    sha256 "2515199c94f945303809de7ec0437b677bee5d6e3900542e3b2d3c437aa39a87"
  end

  resource "h11" do
    url "https://files.pythonhosted.org/packages/01/ee/02a2c011bdab74c6fb3c75474d40b3052059d95df7e73351460c8588d963/h11-0.16.0.tar.gz"
    sha256 "4e35b956cf45792e4caa5885e69fba00bdbc6ffafbfa020300e549b208ee5ff1"
  end

  resource "h2" do
    url "https://files.pythonhosted.org/packages/e7/85/7c366e69d84c17bb778fe41419e1fbcce3033d5b7ce29bbffff0a98b859f/h2-4.4.1.tar.gz"
    sha256 "4e866ffb1a869ae14dd9b5e6beb5c24a13da0495ad72b65925ded182521c1516"
  end

  resource "hpack" do
    url "https://files.pythonhosted.org/packages/26/5b/fcabf6028144a8723726318b07a32c2f3314acdff6265743cf08a344b18e/hpack-4.2.0.tar.gz"
    sha256 "0895cfa3b5531fc65fe439c05eb65144f123bf7a394fcaa56aa423548d8e45c0"
  end

  resource "httpcore2" do
    url "https://files.pythonhosted.org/packages/ee/c4/98a56d2345696b70ce89f794e630dffbeb5629e2aa0387f6ee8974c52f0b/httpcore2-2.18.4.tar.gz"
    sha256 "f8f285fb4c43aa6225502cedc15e12f0f92f1e1db336299f0e2992df9a925458"
  end

  resource "httpx2" do
    url "https://files.pythonhosted.org/packages/11/98/fa05686ed01cbdae6f85d6bc92448f8c432821096a525763716713825c5a/httpx2-2.18.4.tar.gz"
    sha256 "7004a5b106745b48a99065df79d62b7718a5ae8808e50ed2dfc11b0609972e19"
  end

  resource "hyperframe" do
    url "https://files.pythonhosted.org/packages/e1/6c/ff793f5b8bc5e8548f83a26ef776df7490610cd7a6d0678319b3d6aa4e7b/hyperframe-6.2.1.tar.gz"
    sha256 "658cb6ca4f0e58c48650f696e47f77cb4245c717f0ecb26b07eb6adabdc6f12f"
  end

  resource "idna" do
    url "https://files.pythonhosted.org/packages/f4/93/83426e4c44739bb1a111a50d9bbb4a6153da9626b0a662a5abf646d95a02/idna-3.22.tar.gz"
    sha256 "136575f565152762663bf6bd8c7f11b78fc2e31c9b7bc2305c5a7bc61b7788ed"
  end

  resource "truststore" do
    url "https://files.pythonhosted.org/packages/ee/9f/c5201d42a484c061e528825fc8e2d565f5abd50a4ced6fb7d29c4ec99b2b/truststore-0.10.5.tar.gz"
    sha256 "30d36967ccaded5cbb38d602c433f53600036c79d502f4533a49b60a03bbefcd"
  end

  # Homebrew's prebuilt pymupdf/mupdf Python bindings are built by
  # homebrew-core against this Python; the venv below and the PYTHONPATH
  # paths must move together whenever core migrates pymupdf to a newer
  # Python (see issue #60 for what happened when this linkage was left
  # implicit).
  def pymupdf_python
    "python3.15"
  end

  def pymupdf_site_packages
    %w[mupdf pymupdf].map { |name| formula_opt_prefix(name)/Language::Python.site_packages(pymupdf_python) }
  end

  def install
    venv = virtualenv_create(libexec, pymupdf_python)
    venv.pip_install resources
    venv.pip_install buildpath

    # Create wrapper script named x-ray with PyMuPDF in PYTHONPATH
    pymupdf_path = pymupdf_site_packages.join(":")
    (bin/"x-ray").write_env_script libexec/"bin/xray",
                                   PATH:       "#{libexec}/bin:$PATH",
                                   # ${VAR:+:$VAR} appends only when VAR is set; a bare $VAR
                                   # would leave an empty entry that Python treats as cwd
                                   PYTHONPATH: "#{pymupdf_path}${PYTHONPATH:+:$PYTHONPATH}"
  end

  # The command is x-ray on purpose: upstream's console script is xray,
  # but homebrew-core's `xray` formula is the Xray-core proxy and already
  # owns bin/xray, so that name would collide (freelawproject/x-ray#188).
  def caveats
    <<~EOS
      The command is installed as `x-ray`, not `xray` as in the pip and uv
      instructions, because the `xray` formula in homebrew-core is Xray-core.
    EOS
  end

  test do
    # Test that the x-ray command exists
    assert_path_exists bin/"x-ray"

    # Mirror the wrapper's PYTHONPATH so fitz resolves the way it does at
    # runtime instead of relying on the venv's implicit Homebrew .pth entries
    ENV["PYTHONPATH"] = [pymupdf_site_packages.join(":"), ENV["PYTHONPATH"]].reject { |p| p.to_s.empty? }.join(":")

    # Test Python module can be imported with PyMuPDF support
    system libexec/"bin/python", "-c", "import xray; from fitz import Document"

    # End-to-end: exercise the wrapper itself on a minimal PDF
    (testpath/"test.pdf").write <<~PDF
      %PDF-1.4
      1 0 obj<</Type/Catalog/Pages 2 0 R>>endobj
      2 0 obj<</Type/Pages/Kids[3 0 R]/Count 1>>endobj
      3 0 obj<</Type/Page/Parent 2 0 R/MediaBox[0 0 612 792]>>endobj
      trailer<</Root 1 0 R>>
      %%EOF
    PDF
    xray = bin/"x-ray"
    test_pdf = testpath/"test.pdf"
    assert_match "{}", shell_output("#{xray} #{test_pdf}")
  end
end
