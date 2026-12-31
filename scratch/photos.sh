#!/bin/bash
# Sample photos from public repositories, fetched and never committed.
mkdir -p /tmp/p; cd /tmp/p; g=https://raw.githubusercontent.com
for n in dog person horses giraffe kite eagle; do curl -sfo $n.jpg $g/pjreddie/darknet/master/data/$n.jpg; done
curl -sfo beagles.jpg $g/tensorflow/models/master/research/object_detection/test_images/image1.jpg
curl -sfo bulldog.jpg $g/facebookresearch/segment-anything/main/notebooks/images/dog.jpg
curl -sfo groceries.jpg $g/facebookresearch/segment-anything/main/notebooks/images/groceries.jpg
for n in chelsea coffee; do curl -sfo $n.png $g/scikit-image/scikit-image/main/skimage/data/$n.png || curl -sfo $n.png $g/scikit-image/scikit-image/v0.19.3/skimage/data/$n.png; done
curl -sfo street.mp4 $g/intel-iot-devkit/sample-videos/master/person-bicycle-car-detection.mp4
ls -la
