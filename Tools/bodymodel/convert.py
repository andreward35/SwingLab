"""Rewrites MediaPipe's pose model in the iPhone's own model format (Core ML).

The model comes as a TensorFlow Lite file (inside the .task download, which is a zip). The
iPhone runs Core ML, and no converter takes that file directly, so this reads its list of
steps (a few kinds only: convolutions, additions, pooling) and writes the same steps and the
same numbers out again with Apple's coremltools. Only the parts that give the body's joints are
kept; the parts that paint a silhouette are left out.

In:  a 256 x 256 picture of one person, RGB.
Out: "landmarks"  195 numbers: 39 points x (x, y, z in picture pixels, visibility, presence)
     "world"      117 numbers: 39 points x (x, y, z in metres, hips at the centre)
     "presence"   1 number: how sure the model is that a person is there

How the copy works its sums:
  "float32"  in whole numbers, and keeps the model's numbers as whole numbers too (53 MB);
  "compact"  in whole numbers, but keeps the model's numbers in the half-size form they came
             in and widens them as the model is loaded (27 MB, and nothing is lost: the
             original file holds them half-size too);
  "float16"  in half-size numbers throughout, which is what the Neural Engine runs (27 MB).
             On a cloud Mac this one put joints up to 10 pixels from the original's.

usage: convert.py <pose_landmarks_detector.tflite> <out.mlpackage> [compact | float32 | float16]
"""
import sys

import numpy as np
import tflite
import coremltools as ct
from coremltools.converters.mil import Builder as mb

source, out_path = sys.argv[1], sys.argv[2]
how = sys.argv[3] if len(sys.argv) > 3 else "compact"
half, compact = how == "float16", how == "compact"
buffer = open(source, "rb").read()
model = tflite.Model.GetRootAsModel(buffer, 0)
graph = model.Subgraphs(0)
OP = {v: k for k, v in vars(tflite.BuiltinOperator).items() if not k.startswith("_")}
WANTED = {"Identity": "landmarks", "Identity_1": "presence", "Identity_4": "world"}


def kind(op):
    code = model.OperatorCodes(op.OpcodeIndex())
    return OP[max(code.BuiltinCode(), code.DeprecatedBuiltinCode())]


def stored(index):
    """The numbers saved in the file for a tensor, or None when it is worked out as the model runs."""
    tensor = graph.Tensors(index)
    data = model.Buffers(tensor.Buffer()).DataAsNumpy()
    if isinstance(data, int) or data.size == 0:
        return None
    dtype = {tflite.TensorType.FLOAT32: np.float32, tflite.TensorType.FLOAT16: np.float16,
             tflite.TensorType.INT32: np.int32}[tensor.Type()]
    return np.frombuffer(data.tobytes(), dtype=dtype).reshape(tensor.ShapeAsNumpy())


def options(op, cls):
    o = cls()
    o.Init(op.BuiltinOptions().Bytes, op.BuiltinOptions().Pos)
    return o


def same_pads(size, kernel, stride, dilation=1):
    """TensorFlow's "SAME" padding: the spare pixel, when there is one, goes after."""
    reach = (kernel - 1) * dilation + 1
    total = max((-(-size // stride) - 1) * stride + reach - size, 0)
    return total // 2, total - total // 2


def activate(x, code):
    if code == tflite.ActivationFunctionType.NONE:
        return x
    if code == tflite.ActivationFunctionType.RELU:
        return mb.relu(x=x)
    if code == tflite.ActivationFunctionType.RELU6:
        return mb.relu6(x=x)
    raise SystemExit("an activation this converter does not know: %d" % code)


# Which steps the wanted outputs depend on.
makes = {}
for i in range(graph.OperatorsLength()):
    op = graph.Operators(i)
    for j in range(op.OutputsLength()):
        makes[op.Outputs(j)] = i
needed, queue = set(), []
for i in range(graph.OutputsLength()):
    if graph.Tensors(graph.Outputs(i)).Name().decode() in WANTED:
        queue.append(graph.Outputs(i))
while queue:
    tensor = queue.pop()
    if tensor in makes and makes[tensor] not in needed:
        needed.add(makes[tensor])
        op = graph.Operators(makes[tensor])
        queue += [op.Inputs(j) for j in range(op.InputsLength()) if op.Inputs(j) >= 0]
counts = {}
# A convolution's numbers are kept in the file the other way round from how Core ML wants
# them. They are turned as they are read, before being stored, so nothing has to turn them
# when the model runs.
turn_for = {}
for i in needed:
    op = graph.Operators(i)
    if kind(op) == "CONV_2D":
        turn_for[op.Inputs(1)] = (0, 3, 1, 2)
    elif kind(op) == "DEPTHWISE_CONV_2D":
        turn_for[op.Inputs(1)] = (3, 0, 1, 2)
pipeline = ct.PassPipeline.DEFAULT


@mb.program(input_specs=[mb.TensorSpec(shape=(1, 3, 256, 256))], opset_version=ct.target.iOS17)
def program(image):
    values = {graph.Inputs(0): image}      # every picture-shaped value is kept channels-first

    def const(index):
        if index in values:
            return values[index]
        return stored(index)

    for i in range(graph.OperatorsLength()):
        if i not in needed:
            continue
        op, name = graph.Operators(i), kind(graph.Operators(i))
        counts[name] = counts.get(name, 0) + 1
        ins = [op.Inputs(j) for j in range(op.InputsLength())]
        out = op.Outputs(0)
        if name == "DEQUANTIZE":
            kept = stored(ins[0])
            if out in turn_for:
                kept = np.ascontiguousarray(np.transpose(kept, turn_for[out]))
            if compact and kept.dtype == np.float16 and kept.size > 64:
                values[out] = mb.constexpr_cast(source_val=kept, output_dtype="fp32")
            else:
                values[out] = kept.astype(np.float32)
        elif name == "PAD":
            pads = stored(ins[1])           # rows: batch, height, width, channels
            order = [pads[0], pads[3], pads[1], pads[2]]        # as the picture is kept here
            values[out] = mb.pad(x=values[ins[0]], pad=[int(v) for row in order for v in row], mode="constant")
        elif name in ("CONV_2D", "DEPTHWISE_CONV_2D"):
            x = values[ins[0]]
            weight, bias = const(ins[1]), const(ins[2]) if len(ins) > 2 and ins[2] >= 0 else None
            if name == "CONV_2D":
                o = options(op, tflite.Conv2DOptions)
                groups = 1
            else:
                o = options(op, tflite.DepthwiseConv2DOptions)
                groups = int(x.shape[1])
                assert int(weight.shape[0]) == groups, "a depth multiplier other than 1"
            strides, dilations = [o.StrideH(), o.StrideW()], [o.DilationHFactor(), o.DilationWFactor()]
            if o.Padding() == tflite.Padding.SAME:
                pad = list(same_pads(int(x.shape[2]), int(weight.shape[2]), strides[0], dilations[0])) \
                    + list(same_pads(int(x.shape[3]), int(weight.shape[3]), strides[1], dilations[1]))
            else:
                pad = [0, 0, 0, 0]
            y = mb.conv(x=x, weight=weight, bias=bias,
                        strides=strides, dilations=dilations, groups=groups, pad_type="custom", pad=pad)
            values[out] = activate(y, o.FusedActivationFunction())
        elif name == "ADD":
            o = options(op, tflite.AddOptions)
            values[out] = activate(mb.add(x=const(ins[0]), y=const(ins[1])), o.FusedActivationFunction())
        elif name == "MAX_POOL_2D":
            o = options(op, tflite.Pool2DOptions)
            x = values[ins[0]]
            kernel, strides = [o.FilterHeight(), o.FilterWidth()], [o.StrideH(), o.StrideW()]
            if o.Padding() == tflite.Padding.SAME:
                pad = list(same_pads(int(x.shape[2]), kernel[0], strides[0])) + list(same_pads(int(x.shape[3]), kernel[1], strides[1]))
            else:
                pad = [0, 0, 0, 0]
            assert o.FusedActivationFunction() == tflite.ActivationFunctionType.NONE
            values[out] = mb.max_pool(x=x, kernel_sizes=kernel, strides=strides, pad_type="custom", pad=pad)
        elif name == "RESIZE_BILINEAR":
            o = options(op, tflite.ResizeBilinearOptions)
            height, width = [int(v) for v in stored(ins[1])]
            mode = "ALIGN_CORNERS" if o.AlignCorners() else ("UNALIGN_CORNERS" if o.HalfPixelCenters() else "DEFAULT")
            values[out] = mb.resize_bilinear(x=values[ins[0]], target_size_height=height, target_size_width=width, sampling_mode=mode)
        elif name == "RESHAPE":
            x = values[ins[0]]
            shape = [int(v) for v in graph.Tensors(out).ShapeAsNumpy()]
            # Only a column of numbers is reshaped here (one pixel, many channels), so the order
            # of the numbers is the same whichever way round the picture is kept.
            assert int(x.shape[2]) == 1 and int(x.shape[3]) == 1 and len(shape) == 2
            values[out] = mb.reshape(x=x, shape=shape)
        elif name == "LOGISTIC":
            values[out] = mb.sigmoid(x=values[ins[0]])
        else:
            raise SystemExit("a step this converter does not know: " + name)
    results = []
    for i in range(graph.OutputsLength()):
        label = WANTED.get(graph.Tensors(graph.Outputs(i)).Name().decode())
        if label:
            results.append(mb.identity(x=values[graph.Outputs(i)], name=label))
    return results


print("steps kept:", ", ".join("%s %d" % item for item in sorted(counts.items())))
converted = ct.convert(
    program, convert_to="mlprogram", minimum_deployment_target=ct.target.iOS17,
    compute_precision=ct.precision.FLOAT16 if half else ct.precision.FLOAT32,
    pass_pipeline=pipeline,
    inputs=[ct.ImageType(name="image", shape=(1, 3, 256, 256), scale=1 / 255.0, color_layout=ct.colorlayout.RGB)])
converted.short_description = "MediaPipe BlazePose GHUM pose landmarks, rewritten for Core ML"
converted.author = "Google (MediaPipe); converted for SwingLab"
converted.license = "Apache License 2.0"
converted.save(out_path)
print("saved", out_path, "as", how)
