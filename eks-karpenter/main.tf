terraform {
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }
}

provider "aws" {
  region = var.region
}

# create vpc
resource "aws_vpc" "main" {
  cidr_block = "172.16.0.0/16"

  enable_dns_support   = true
  enable_dns_hostnames = true

  tags = {
    Name = "${var.NAME}-vpc"
  }

}

resource "aws_subnet" "public-1" {
  vpc_id                  = aws_vpc.main.id
  cidr_block              = "172.16.1.0/24"
  availability_zone       = "eu-west-1a"
  map_public_ip_on_launch = true

  tags = {
    Name = "${var.NAME}-public-subnet-1a",
    "kubernetes.io/role/elb" = 1
  }
}

resource "aws_subnet" "public-2" {
  vpc_id                  = aws_vpc.main.id
  availability_zone       = "eu-west-1b"
  cidr_block              = "172.16.2.0/24"
  map_public_ip_on_launch = true

  tags = {
    Name = "${var.NAME}-public-subnet-1b",
    "kubernetes.io/role/elb" = 1
  }
}

resource "aws_subnet" "public-3" {
  vpc_id                  = aws_vpc.main.id
  availability_zone       = "eu-west-1c"
  cidr_block              = "172.16.3.0/24"
  map_public_ip_on_launch = true

  tags = {
    Name = "${var.NAME}-public-subnet-1c",
    "kubernetes.io/role/elb" = 1
  }
}

resource "aws_internet_gateway" "igw" {
  vpc_id = aws_vpc.main.id

  tags = {
    Name = "${var.NAME}-igw"
  }
}

resource "aws_route_table" "public" {
  vpc_id = aws_vpc.main.id

  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.igw.id
  }

  tags = {
    Name = "${var.NAME}-public-route-table"
  }
}


resource "aws_route_table_association" "public-1" {
  subnet_id      = aws_subnet.public-1.id
  route_table_id = aws_route_table.public.id
}

resource "aws_route_table_association" "public-2" {
  subnet_id      = aws_subnet.public-2.id
  route_table_id = aws_route_table.public.id
}

resource "aws_route_table_association" "public-3" {
  subnet_id      = aws_subnet.public-3.id
  route_table_id = aws_route_table.public.id
}

# private subnets

resource "aws_subnet" "private-1" {
  vpc_id                  = aws_vpc.main.id
  availability_zone       = "eu-west-1a"
  cidr_block              = "172.16.9.0/24"
  map_public_ip_on_launch = false

  tags = {
    Name = "${var.NAME}-private-subnet-1a",
    "kubernetes.io/role/internal-elb" = 1,
    "karpenter.sh/discovery" = "${var.NAME}-cluster"
  }
}

resource "aws_subnet" "private-2" {
  vpc_id                  = aws_vpc.main.id
  availability_zone       = "eu-west-1b"
  cidr_block              = "172.16.27.0/24"
  map_public_ip_on_launch = false

  tags = {
    Name = "${var.NAME}-private-subnet-1b",
    "kubernetes.io/role/internal-elb" = 1,
    "karpenter.sh/discovery" = "${var.NAME}-cluster"
  }
}

resource "aws_eip" "eip-1" {

  domain = "vpc"

  tags = {
    Name = "${var.NAME}-nat-eip-1"
  }
}

resource "aws_eip" "eip-2" {

  domain = "vpc"

  tags = {
    Name = "${var.NAME}-nat-eip-2"
  }
}

resource "aws_nat_gateway" "nat-1" {
  allocation_id = aws_eip.eip-1.id
  subnet_id     = aws_subnet.public-1.id

  tags = {
    Name = "${var.NAME}-nat-gateway-1a"
  }
}

resource "aws_nat_gateway" "nat-2" {
  allocation_id = aws_eip.eip-2.id
  subnet_id     = aws_subnet.public-2.id

  tags = {
    Name = "${var.NAME}-nat-gateway-1b"
  }
}

resource "aws_route_table" "private-1" {
  vpc_id = aws_vpc.main.id

  route {
    cidr_block     = "0.0.0.0/0"
    nat_gateway_id = aws_nat_gateway.nat-1.id
  }

  tags = {
    Name = "${var.NAME}-private-rt-1a"
  }
}

resource "aws_route_table" "private-2" {
  vpc_id = aws_vpc.main.id

  route {
    cidr_block     = "0.0.0.0/0"
    nat_gateway_id = aws_nat_gateway.nat-2.id
  }

  tags = {
    Name = "${var.NAME}-private-rt-1b"
  }
}

resource "aws_route_table_association" "private-1" {
  subnet_id      = aws_subnet.private-1.id
  route_table_id = aws_route_table.private-1.id
}

resource "aws_route_table_association" "private-2" {
  subnet_id      = aws_subnet.private-2.id
  route_table_id = aws_route_table.private-2.id
}


# create eks cluster
resource "aws_eks_cluster" "demo" {
  name = "${var.NAME}-cluster"
  version = "1.37"

  access_config {
    authentication_mode = "API"
  }

  role_arn = var.eks_cluster_role_arn

  vpc_config {
    subnet_ids = [aws_subnet.private-1.id, aws_subnet.private-2.id]
  }

  tags = {
    Name = "${var.NAME}-cluster"
  }

#   # eks auto mode configuration

#   # bootstrap_self_managed_addons = false

#   # compute_config {
#   #   enabled       = true
#   #   node_pools    = ["general-purpose", "system"]
#   #   node_role_arn = var.auto_mode_node_role_arn
#   # }

#   # # Auto Mode: required to go with compute_config
#   # kubernetes_network_config {
#   #   elastic_load_balancing {
#   #     enabled = true
#   #   }
#   # }

#   # # Auto Mode: required to go with compute_config
#   # storage_config {
#   #   block_storage {
#   #     enabled = true
#   #   }
#   # }

}

resource "aws_ec2_tag" "karpenter_cluster_sg" {
  resource_id = aws_eks_cluster.demo.vpc_config[0].cluster_security_group_id
  key         = "karpenter.sh/discovery"
  value       = aws_eks_cluster.demo.name
}


resource "aws_eks_node_group" "demo" {
  cluster_name    = aws_eks_cluster.demo.name
  node_group_name = "${var.NAME}-demo-ng"
  node_role_arn   = var.node_group_role_arn
  subnet_ids      = [aws_subnet.private-1.id, aws_subnet.private-2.id]
  instance_types  = ["t3.medium"] # optional, default is "t3.medium"

  # remote_access {
  #   ec2_ssh_key               = var.worker_nodes_key
  # }

  labels = {
    environment = "dev",
    family      = "t3.medium"
  }

  scaling_config {
    desired_size = 2
    max_size     = 5
    min_size     = 1
  }

  update_config {
    max_unavailable = 1
  }
}

resource "aws_eks_access_entry" "access_1" {
  cluster_name  = aws_eks_cluster.demo.name
  principal_arn = var.access_entry_1
  type          = "STANDARD"
}

resource "aws_eks_access_policy_association" "access_policy_association_1" {
  cluster_name  = aws_eks_cluster.demo.name
  policy_arn    = "arn:aws:eks::aws:cluster-access-policy/AmazonEKSClusterAdminPolicy"
  principal_arn = aws_eks_access_entry.access_1.principal_arn

  access_scope {
    type = "cluster"
  }
}

resource "aws_eks_access_entry" "access_2" {
  cluster_name  = aws_eks_cluster.demo.name
  principal_arn = var.access_entry_2
  type          = "STANDARD"
}

resource "aws_eks_access_policy_association" "access_policy_association_2" {
  cluster_name  = aws_eks_cluster.demo.name
  policy_arn    = "arn:aws:eks::aws:cluster-access-policy/AmazonEKSClusterAdminPolicy"
  principal_arn = aws_eks_access_entry.access_2.principal_arn

  access_scope {
    type = "cluster"
  }
}

resource "aws_eks_addon" "pod_identity_agent" {
  cluster_name = aws_eks_cluster.demo.name
  addon_name   = "eks-pod-identity-agent"
}

data "aws_iam_policy_document" "pod_identity_trust" {
  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRole", "sts:TagSession"]

    principals {
      type        = "Service"
      identifiers = ["pods.eks.amazonaws.com"]
    }
  }
}

# resource "aws_eks_addon" "efs_csi_driver" {
#   cluster_name = aws_eks_cluster.demo.name
#   addon_name   = "aws-efs-csi-driver"

#   depends_on = [aws_eks_pod_identity_association.efs_csi_association]

# }


# resource "aws_iam_role" "efs_csi_pod_identity_role" {
#   name               = "tf-efs-csi-driver-role"
#   assume_role_policy = data.aws_iam_policy_document.pod_identity_trust.json
# }

# resource "aws_iam_role_policy_attachment" "efs_csi_pod_identity_policy_attachment" {
#   role       = aws_iam_role.efs_csi_pod_identity_role.name
#   policy_arn = "arn:aws:iam::aws:policy/service-role/AmazonEFSCSIDriverPolicy"
# }

# resource "aws_eks_pod_identity_association" "efs_csi_association" {
#   cluster_name    = aws_eks_cluster.demo.name
#   namespace       = "kube-system"
#   service_account = "efs-csi-controller-sa"
#   role_arn        = aws_iam_role.efs_csi_pod_identity_role.arn

#   depends_on = [aws_eks_addon.pod_identity_agent]
# }

# resource "aws_eks_addon" "ebs_csi_driver" {
#   cluster_name = aws_eks_cluster.demo.name
#   addon_name   = "aws-ebs-csi-driver"

#   depends_on = [aws_eks_pod_identity_association.ebs_csi_association]

# }

# resource "aws_iam_role" "ebs_csi_pod_identity_role" {
#   name               = "tf-ebs-csi-driver-role"
#   assume_role_policy = data.aws_iam_policy_document.pod_identity_trust.json
# }

# resource "aws_iam_role_policy_attachment" "ebs_csi_pod_identity_policy_attachment" {
#   role       = aws_iam_role.ebs_csi_pod_identity_role.name
#   policy_arn = "arn:aws:iam::aws:policy/service-role/AmazonEBSCSIDriverPolicy"
# }

# resource "aws_eks_pod_identity_association" "ebs_csi_association" {
#   cluster_name    = aws_eks_cluster.demo.name
#   namespace       = "kube-system"
#   service_account = "ebs-csi-controller-sa"
#   role_arn        = aws_iam_role.ebs_csi_pod_identity_role.arn

#   depends_on = [aws_eks_addon.pod_identity_agent]
# }


# create an EKS addon for the VPC CNI plugin with network policy enabled

# resource "aws_eks_addon" "vpc_cni" {
#   cluster_name = aws_eks_cluster.demo.name
#   addon_name   = "vpc-cni"

#   configuration_values = jsonencode({
#     enableNetworkPolicy = "true"
#   })

#   resolve_conflicts_on_update = "OVERWRITE"
# }

# karpenter configuration

resource "aws_iam_role" "karpenter_node_role" {
  name = "KarpenterNodeRole-${aws_eks_cluster.demo.name}"

  assume_role_policy = jsonencode({
    "Version": "2012-10-17",
    "Statement": [
        {
            "Effect": "Allow",
            "Principal": {
                "Service": "ec2.amazonaws.com"
            },
            "Action": "sts:AssumeRole"
        }
    ]
})
}

resource "aws_iam_role_policy_attachment" "karpenter_node_policy_attachment" {
  role       = aws_iam_role.karpenter_node_role.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonEKSWorkerNodePolicy"
}

resource "aws_iam_role_policy_attachment" "karpenter_node_ecr_policy_attachment" {
  role       = aws_iam_role.karpenter_node_role.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonEC2ContainerRegistryPullOnly"
}

resource "aws_iam_role_policy_attachment" "karpenter_node_cni_policy_attachment" {
  role       = aws_iam_role.karpenter_node_role.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonEKS_CNI_Policy"
}

resource "aws_iam_role_policy_attachment" "karpenter_node_ssm_policy_attachment" {
  role       = aws_iam_role.karpenter_node_role.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

resource "aws_iam_role" "karpenter_controller_role" {
  name = "KarpenterControllerRole-${aws_eks_cluster.demo.name}"

  assume_role_policy = jsonencode({
    "Version": "2012-10-17",
    "Statement": [
        {
            "Effect": "Allow",
            "Principal": {
                "Service": [
                    "pods.eks.amazonaws.com"
                ]
            },
            "Action": [
                "sts:AssumeRole",
                "sts:TagSession"
            ]
        }
    ]
})
}

resource "aws_iam_role_policy" "karpenter_controller_policy" {
  name = "KarpenterControllerPolicy-${aws_eks_cluster.demo.name}"
  role = aws_iam_role.karpenter_controller_role.id

  policy = jsonencode({
    "Statement": [
        {
            "Action": [
                "ssm:GetParameter",
                "ec2:DescribeImages",
                "ec2:RunInstances",
                "ec2:DescribeSubnets",
                "ec2:DescribeSecurityGroups",
                "ec2:DescribeLaunchTemplates",
                "ec2:DescribeInstances",
                "ec2:DescribeInstanceTypes",
                "ec2:DescribeInstanceTypeOfferings",
                "ec2:DeleteLaunchTemplate",
                "ec2:CreateTags",
                "ec2:CreateLaunchTemplate",
                "ec2:CreateFleet",
                "ec2:DescribeSpotPriceHistory",
                "pricing:GetProducts"
            ],
            "Effect": "Allow",
            "Resource": "*",
            "Sid": "Karpenter"
        },
        {
            "Action": [
                "ec2:TerminateInstances",
                "ec2:RebootInstances"
            ],
            "Condition": {
                "StringLike": {
                    "ec2:ResourceTag/karpenter.sh/nodepool": "*"
                }
            },
            "Effect": "Allow",
            "Resource": "*",
            "Sid": "ConditionalEC2Termination"
        },
        {
            "Effect": "Allow",
            "Action": "iam:PassRole",
            "Resource": "arn:aws:iam::${var.AWS_ACCOUNT_ID}:role/KarpenterNodeRole-${aws_eks_cluster.demo.name}",
            "Sid": "PassNodeIAMRole"
        },
        {
            "Effect": "Allow",
            "Action": "eks:DescribeCluster",
            "Resource": "arn:aws:eks:${var.region}:${var.AWS_ACCOUNT_ID}:cluster/${aws_eks_cluster.demo.name}",
            "Sid": "EKSClusterEndpointLookup"
        },
        {
            "Sid": "AllowScopedInstanceProfileCreationActions",
            "Effect": "Allow",
            "Resource": "*",
            "Action": [
                "iam:CreateInstanceProfile"
            ],
            "Condition": {
                "StringEquals": {
                    "aws:RequestTag/kubernetes.io/cluster/${aws_eks_cluster.demo.name}": "owned",
                    "aws:RequestTag/topology.kubernetes.io/region": "${var.region}"
                },
                "StringLike": {
                    "aws:RequestTag/karpenter.k8s.aws/ec2nodeclass": "*"
                }
            }
        },
        {
            "Sid": "AllowScopedInstanceProfileTagActions",
            "Effect": "Allow",
            "Resource": "*",
            "Action": [
                "iam:TagInstanceProfile"
            ],
            "Condition": {
                "StringEquals": {
                    "aws:ResourceTag/kubernetes.io/cluster/${aws_eks_cluster.demo.name}": "owned",
                    "aws:ResourceTag/topology.kubernetes.io/region": "${var.region}",
                    "aws:RequestTag/kubernetes.io/cluster/${aws_eks_cluster.demo.name}": "owned",
                    "aws:RequestTag/topology.kubernetes.io/region": "${var.region}"
                },
                "StringLike": {
                    "aws:ResourceTag/karpenter.k8s.aws/ec2nodeclass": "*",
                    "aws:RequestTag/karpenter.k8s.aws/ec2nodeclass": "*"
                }
            }
        },
        {
            "Sid": "AllowScopedInstanceProfileActions",
            "Effect": "Allow",
            "Resource": "*",
            "Action": [
                "iam:AddRoleToInstanceProfile",
                "iam:RemoveRoleFromInstanceProfile",
                "iam:DeleteInstanceProfile"
            ],
            "Condition": {
                "StringEquals": {
                    "aws:ResourceTag/kubernetes.io/cluster/${aws_eks_cluster.demo.name}": "owned",
                    "aws:ResourceTag/topology.kubernetes.io/region": "${var.region}"
                },
                "StringLike": {
                    "aws:ResourceTag/karpenter.k8s.aws/ec2nodeclass": "*"
                }
            }
        },
        {
            "Sid": "AllowInstanceProfileReadActions",
            "Effect": "Allow",
            "Resource": "*",
            "Action": "iam:GetInstanceProfile"
        },
        {
            "Sid": "AllowUnscopedInstanceProfileListAction",
            "Effect": "Allow",
            "Resource": "*",
            "Action": "iam:ListInstanceProfiles"
        }
    ],
    "Version": "2012-10-17"
})
}

resource "aws_eks_pod_identity_association" "karpenter_controller_association" {
  cluster_name    = aws_eks_cluster.demo.name
  namespace       = "kube-system"
  service_account = "karpenter"
  role_arn        = aws_iam_role.karpenter_controller_role.arn
}

resource "aws_eks_access_entry" "karpenter_access_entry" {
  cluster_name      = aws_eks_cluster.demo.name
  principal_arn     = aws_iam_role.karpenter_node_role.arn
  type              = "EC2_LINUX"
}
